# Waits for a video that an AI agent asked OpenRouter for (Crm::Ai::MediaCreation)
# and sends it in the conversation when it is ready. It asks every
# VIDEO_POLL_INTERVAL, at most VIDEO_POLLS times (about 20 minutes).
#
# The usage row of the video (pending, holding the estimate in the budget) gets
# the real cost and the outcome. The video goes out as an answer of the agent
# (Crm::Outbound), so it does not go when a person took the conversation, it
# was closed or the AI was blocked for the contact: then, and when the video
# fails, the team gets a private note.
class Crm::AiAgents::VideoCreationJob < ApplicationJob
  queue_as :default

  def perform(usage_id, job_id, message_id, poll = 1)
    usage = CrmAiUsage.find_by(id: usage_id, status: 'pending', feature: Crm::Ai::MediaCreation::VIDEO_FEATURE)
    return if usage.nil?

    @usage = usage
    @job_id = job_id
    @message_id = message_id
    @poll = poll
    check
  end

  private

  def check
    key = Crm::Ai::MediaCreation.key_for(@usage.account)
    return give_up('media_key_removed', keep_estimate: true) if key.nil?

    @api = Crm::Ai::MediaCreation::Api.new(key.api_key)
    answer = @api.video(@job_id)
    return finished(answer) if answer[:status] == Crm::Ai::MediaCreation::VIDEO_DONE
    return wait_more if Crm::Ai::MediaCreation::VIDEO_WAITING.include?(answer[:status])

    give_up("media_video_#{answer[:status].presence || 'failed'}".first(60), cost_usd: answer[:cost_usd])
  rescue Crm::Ai::MediaCreation::Api::Error => e
    # A slow or busy moment of OpenRouter: try again at the next round.
    wait_more(e.code)
  end

  def wait_more(error_code = nil)
    return give_up(error_code ? "media_#{error_code}" : 'media_timeout', keep_estimate: true) if @poll >= Crm::Ai::MediaCreation::VIDEO_POLLS

    self.class.set(wait: Crm::Ai::MediaCreation::VIDEO_POLL_INTERVAL).perform_later(@usage.id, @job_id, @message_id, @poll + 1)
  end

  def finished(answer)
    bytes = @api.video_content(@job_id)
    cost = Crm::Ai::MediaCreation.cents(answer[:cost_usd]) || @usage.cost_cents
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(bytes), filename: 'video.mp4', content_type: 'video/mp4', identify: false)
    close('ok', cost)
    deliver(blob)
  rescue Crm::Ai::MediaCreation::Api::Error => e
    give_up("media_#{e.code}", cost_usd: answer[:cost_usd])
  end

  def deliver(blob)
    reason = conversation && agent ? Crm::AiAgents.delivery_skip_reason(conversation) : 'conversation_gone'
    if reason
      blob.purge_later
      note('crm_ai_agents.media_creation.video_not_sent')
    else
      Crm::Outbound.enqueue(conversation: conversation, content: '', source_type: Crm::AiAgents::OUTBOUND_SOURCE, source_id: @message_id,
                            sender: agent.agent_bot, payload: { attachment: { blob_id: blob.id } })
    end
  end

  # keep_estimate: OpenRouter may have charged it (it was not seen failing), so the budget keeps the estimate.
  def give_up(code, cost_usd: nil, keep_estimate: false)
    cost = Crm::Ai::MediaCreation.cents(cost_usd) || (keep_estimate ? @usage.cost_cents : 0)
    close('error', cost, code)
    note('crm_ai_agents.media_creation.video_failed')
  end

  def close(status, cost, error_code = nil)
    @usage.update!(status: status, cost_cents: cost, error_code: error_code, latency_ms: ((Time.current - @usage.created_at) * 1000).round)
    Crm::Ai::Budget.new(@usage.account).check_threshold! if cost.to_d.positive?
  end

  def note(key)
    return if conversation.nil? || agent.nil?

    Crm::AiAgents.add_note(agent, conversation, key)
  end

  def conversation
    return @conversation if defined?(@conversation)

    @conversation = Conversation.find_by(id: @usage.conversation_id, account_id: @usage.account_id)
  end

  def agent
    return @agent if defined?(@agent)

    @agent = CrmAiAgent.find_by(id: @usage.source_id, account_id: @usage.account_id) if @usage.source_type == 'CrmAiAgent'
  end
end
