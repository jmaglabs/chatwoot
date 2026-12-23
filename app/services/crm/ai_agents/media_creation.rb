# Imagens e vídeos of one answer of an AI agent (Crm::Ai::MediaCreation): the
# tools create_image and, when the agent may, create_video. Built by
# Crm::AiTools::Toolbox, as the web search.
#
# Rules kept here, not only in the prompt:
# - only when the administrator turned it on for the agent and the account has
#   the OpenRouter key turned on, with a model chosen;
# - at most MAX_IMAGES_PER_ANSWER image per answer, MAX_IMAGES_PER_CONVERSATION
#   images and MAX_VIDEOS_PER_CONVERSATION video per conversation (counted in CrmAiUsage);
# - in the test of the agent nothing is created (it is paid): the model is told what would happen;
# - the image is made while the model writes (outside the conversation lock) and
#   goes before the text of the answer, only when that answer is the one sent
#   (Crm::AiAgents::Responder); else it is thrown away;
# - the video is asked for now and sent minutes later by Crm::AiAgents::VideoCreationJob;
# - the description is never written in a log nor kept: only the status and the time go to Execuções.
class Crm::AiAgents::MediaCreation
  FAILED_INSTRUCTION = 'The image or video could not be created now. Do not try again and do not mention technical details: ' \
                       'tell the customer it was not possible and go on helping with words.'.freeze
  LIMIT_INSTRUCTION = 'No more images or videos in this conversation. Go on helping with words.'.freeze

  def initialize(agent:, conversation: nil, source_id: nil, toolbox: nil, activity: nil, test: false) # rubocop:disable Metrics/ParameterLists
    @agent = agent
    @conversation = conversation
    @source_id = source_id
    @toolbox = toolbox
    @activity = activity
    @test = test
    @images = []
  end

  def allowed?(kind = :image)
    return false unless @agent.respond_to?(:media_creation) && Crm::Ai::MediaCreation.mode_includes?(@agent.media_creation, kind)

    model = kind == :video ? @agent.video_model : @agent.image_model
    model.present? && Crm::Ai::MediaCreation.key_for(@agent.account).present?
  end

  def tools
    list = []
    list << Crm::AiAgents::CreateImageTool.new(session: self) if allowed?(:image)
    list << Crm::AiAgents::CreateVideoTool.new(session: self) if allowed?(:video)
    list
  end

  def prompt_section
    return unless allowed?(:image)

    video = allowed?(:video)
    <<~TEXT.strip
      ## Images and videos
      You can call create_image to make an image#{video ? ' and create_video to make a short video (it takes some minutes and arrives after your answer)' : ''} and send it to the customer.
      - Use it only when the customer asks for an image#{video ? ' or a video' : ''}, or clearly needs one to understand something. Each one is paid: never make one on your own initiative nor several in a row.
      - Describe in the tool what must be in it, in plain words. Never put the customer's personal data in the description: no names, phones, e-mails or documents.
      - Never promise a real photo of a product, place or person of the company: what you make is an illustration made by AI, and you say so.
      - The image goes with your answer: write a short text about it and do not paste any link.
      - When it fails or the limit is reached, do not insist: say it was not possible and go on helping with words.
    TEXT
  end

  # Called by CreateImageTool#execute while the model writes. Returns what the model reads.
  def create_image(description, shape)
    description = clean(description)
    return { error: 'empty_description', instruction: 'Describe in a few plain words what the image must show.' } if description.blank?
    return limit(:image) unless room?(:image)
    return simulated('create_image') if @test

    @activity&.tool!(I18n.t('crm_ai_agents.media_creation.activity_image'))
    outcome = creator(:image).image(description, shape: shape)
    step('create_image', outcome)
    return { error: 'image_failed', instruction: FAILED_INSTRUCTION } unless outcome.ok?

    @images << outcome.blob
    { status: 'ok', instruction: 'The image is ready and goes with your answer. Write a short text about it, without links.' }
  ensure
    @activity&.typing!
  end

  # Called by CreateVideoTool#execute.
  def create_video(description, shape)
    description = clean(description)
    return { error: 'empty_description', instruction: 'Describe in a few plain words what the video must show.' } if description.blank?
    return limit(:video) unless room?(:video)
    return simulated('create_video') if @test

    @activity&.tool!(I18n.t('crm_ai_agents.media_creation.activity_video'))
    outcome = creator(:video).submit_video(description, shape: shape)
    step('create_video', outcome)
    return { error: 'video_failed', instruction: FAILED_INSTRUCTION } unless outcome.ok?

    Crm::AiAgents::VideoCreationJob.set(wait: Crm::Ai::MediaCreation::VIDEO_POLL_INTERVAL)
                                   .perform_later(outcome.usage.id, outcome.job_id, @source_id)
    { status: 'started', instruction: 'The video is being made and will be sent in this conversation in some minutes. ' \
                                      'Tell the customer that, in plain words.' }
  ensure
    @activity&.typing!
  end

  # Inside the conversation lock, before the text of the answer: the queued rows of the images.
  def deliver
    rows = @images.flat_map do |blob|
      Array(Crm::Outbound.enqueue(conversation: @conversation, content: '', source_type: Crm::AiAgents::OUTBOUND_SOURCE,
                                  source_id: @source_id, sender: @agent.agent_bot, payload: { attachment: { blob_id: blob.id } }))
    end
    @delivered = true
    rows
  end

  # The images of an answer that was not sent (a handoff, another agent took the turn, a person took over).
  def discard
    @images.each(&:purge_later) unless @delivered
  end

  private

  def creator(kind)
    Crm::Ai::MediaCreation::Creator.new(agent: @agent, conversation: @conversation, kind: kind)
  end

  def clean(description)
    description.to_s.squish.first(Crm::Ai::MediaCreation::MAX_PROMPT)
  end

  def room?(kind)
    return false if kind == :image && @images.size >= Crm::Ai::MediaCreation::MAX_IMAGES_PER_ANSWER
    return true if @conversation&.id.nil?

    feature, max = if kind == :image
                     [Crm::Ai::MediaCreation::IMAGE_FEATURE, Crm::Ai::MediaCreation::MAX_IMAGES_PER_CONVERSATION]
                   else
                     [Crm::Ai::MediaCreation::VIDEO_FEATURE, Crm::Ai::MediaCreation::MAX_VIDEOS_PER_CONVERSATION]
                   end
    used = CrmAiUsage.where(account_id: @agent.account_id, conversation_id: @conversation.id, feature: feature)
    # A failure with cost (e.g. a video that timed out) may have been charged, so it counts too.
    used.where(status: %w[ok pending]).or(used.where(status: 'error').where('cost_cents > 0')).count < max
  end

  def limit(kind)
    @toolbox&.add_result(tool: kind == :video ? 'create_video' : 'create_image', media: true, status: 'limit')
    { error: 'too_many', instruction: LIMIT_INSTRUCTION }
  end

  def simulated(tool)
    @toolbox&.add_result(tool: tool, media: true, status: 'simulated')
    { status: 'not_run_in_test', instruction: 'This is a test: nothing was created (it is paid). Tell the user what you would send.' }
  end

  def step(tool, outcome)
    usage = outcome.usage
    @toolbox&.add_result({ tool: tool, media: true, status: outcome.ok? ? 'ok' : 'error', error_code: outcome.code,
                           model: usage&.model, latency_ms: usage&.latency_ms }.compact)
  end
end
