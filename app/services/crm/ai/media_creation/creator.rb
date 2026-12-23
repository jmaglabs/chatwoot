# Creates an image, or asks for a video, for an AI agent (Crm::Ai::MediaCreation),
# with the same checks and the same usage row of every AI call (Crm::Ai::Client):
# AI on, the OpenRouter key turned on, the monthly budget and the AI not blocked
# for the contact. The row holds an estimate while it runs and gets the real cost
# that OpenRouter reports (usage.cost) at the end; a failure before that costs nothing.
#
#   creator = Crm::Ai::MediaCreation::Creator.new(agent: agent, conversation: conversation, kind: :image)
#   outcome = creator.image('a red bicycle on a beach', shape: 'square')
#   outcome.ok? ? outcome.blob : outcome.code
#
#   outcome = Crm::Ai::MediaCreation::Creator.new(agent: agent, conversation: conversation, kind: :video).submit_video('...')
#   outcome.ok? ? outcome.job_id : outcome.code # the row stays pending until Crm::AiAgents::VideoCreationJob ends it
class Crm::Ai::MediaCreation::Creator < Crm::Ai::Client
  # blob: the image saved; job_id: the video job; usage: the CrmAiUsage row (nil when the AI is blocked for the contact).
  Outcome = Data.define(:code, :blob, :job_id, :usage) do
    def ok?
      code.nil?
    end
  end

  def initialize(agent:, conversation:, kind:)
    feature = kind == :video ? Crm::Ai::MediaCreation::VIDEO_FEATURE : Crm::Ai::MediaCreation::IMAGE_FEATURE
    super(account: agent.account, feature: feature, source: agent, conversation: conversation, agent: agent)
    @kind = kind
    @model_id = kind == :video ? agent.video_model : agent.image_model
  end

  def image(prompt, shape: nil)
    started_with(estimate: Crm::Ai::MediaCreation::IMAGE_ESTIMATE_CENTS) do |reservation, started|
      model = Crm::Ai::MediaCreation::Catalog.image(@model_id)
      answer = api.image(model: @model_id, prompt: prompt, aspect_ratio: ratio(shape, model&.shapes),
                         output_format: ('png' if model&.output_format))
      @cost_cents = Crm::Ai::MediaCreation.cents(answer[:cost_usd]) || Crm::Ai::MediaCreation::IMAGE_ESTIMATE_CENTS
      blob = save_image(answer)
      usage = record_usage(blob ? 'ok' : 'error', error_code: (@problem unless blob), latency_ms: elapsed_ms(started), reservation: reservation)
      Outcome.new(code: blob ? nil : @problem, blob: blob, job_id: nil, usage: usage)
    end
  end

  # Only asks: the video comes minutes later. The row stays pending, holding the estimate in the budget.
  def submit_video(prompt, shape: nil)
    model = Crm::Ai::MediaCreation::Catalog.video(@model_id)
    return failed_before_call('video_model_unavailable') if model.nil?

    estimate = video_estimate(model)
    started_with(estimate: estimate) do |reservation, _started|
      job = api.submit_video(model: @model_id, prompt: prompt, duration: model.seconds, aspect_ratio: ratio(shape, model.shapes))
      Outcome.new(code: nil, blob: nil, job_id: job[:id], usage: reservation)
    end
  end

  private

  # Runs a call with the budget reserved; an error of OpenRouter becomes a failed row without cost.
  def started_with(estimate:)
    return Outcome.new(code: 'contact_ai_blocked', blob: nil, job_id: nil, usage: nil) if Crm::AiAgents.contact_ai_blocked?(@conversation)

    reason, reservation = reserve(estimate)
    return Outcome.new(code: reason.to_s, blob: nil, job_id: nil, usage: blocked(reason).usage) if reason

    started = monotonic_now
    begin
      yield reservation, started
    rescue Crm::Ai::MediaCreation::Api::Error => e
      Rails.logger.warn("CRM AI #{feature} call failed for account #{account.id}: #{e.code}")
      @cost_cents = 0
      usage = record_usage('error', error_code: "media_#{e.code}", latency_ms: elapsed_ms(started), reservation: reservation)
      Outcome.new(code: usage.error_code, blob: nil, job_id: nil, usage: usage)
    rescue StandardError
      release(reservation)
      raise
    end
  end

  def failed_before_call(code)
    @cost_cents = 0
    Outcome.new(code: code, blob: nil, job_id: nil, usage: record_usage('error', error_code: code))
  end

  def api
    @api ||= Crm::Ai::MediaCreation::Api.new(key&.api_key)
  end

  def key
    return @key if defined?(@key)

    @key = Crm::Ai::MediaCreation.key_for(account)
  end

  # Without the OpenRouter key (or with it turned off) the call is blocked as any AI without a key.
  def blocked_reason(estimated_cents = 0)
    reason_with(key.present? && @model_id.present?, estimated_cents)
  end

  def ratio(shape, shapes)
    Crm::Ai::MediaCreation::SHAPES[shape.to_s] if shapes&.include?(shape.to_s)
  end

  def video_estimate(model)
    seconds = model.seconds || Crm::Ai::MediaCreation::VIDEO_ESTIMATE_SECONDS
    price = model.max_price_per_second
    price ? Crm::Ai::MediaCreation.cents(price * seconds) : Crm::Ai::MediaCreation::VIDEO_FALLBACK_ESTIMATE_CENTS
  end

  # A JPEG or PNG up to the WhatsApp limit. The image is paid even when it cannot be sent.
  def save_image(answer)
    bytes = answer[:bytes].to_s
    content_type = answer[:content_type].presence || Marcel::MimeType.for(StringIO.new(bytes))
    return problem!('media_image_format') unless Crm::Ai::MediaCreation::IMAGE_TYPES.include?(content_type)
    return problem!('media_too_large') if bytes.bytesize > Crm::Ai::MediaCreation::MAX_IMAGE_BYTES
    return problem!('media_bad_answer') if bytes.empty?

    ActiveStorage::Blob.create_and_upload!(io: StringIO.new(bytes), filename: "imagem.#{content_type.split('/').last}",
                                           content_type: content_type, identify: false)
  rescue StandardError => e
    Rails.logger.warn("[CRM AI agents] created image not saved for conversation #{@conversation&.id}: #{e.class}")
    problem!('media_upload_failed')
  end

  def problem!(code)
    @problem = code
    nil
  end

  def usage_identity
    { account: account, feature: feature, source_type: source_type, source_id: source_id, conversation_id: @conversation&.id,
      provider: Crm::Ai::MediaCreation::PROVIDER, model: @model_id.to_s.first(120).presence, background_run_id: CrmAiBackgroundRun.current_id }
  end

  def token_counts(_llm, _response)
    [0, 0]
  end

  # What OpenRouter said it cost (the estimate while it was not known).
  def cost_of(_model, _input, _output)
    @cost_cents || 0
  end
end
