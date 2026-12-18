# Goes through the pending recipients of a running campaign, a batch at a
# time (Crm::Campaigns::ProcessJob calls it again while some are left).
#
# kind message: the message (with the follow-up variables filled in) goes to
#   Crm::Outbound, so the inbox brakes, the account pause and the contact
#   opt-out apply. When every bubble was skipped the recipient is `skipped`
#   with that reason; otherwise `queued`.
# kind flow: Crm::Followups::Starter enrolls the conversation (reason
#   `campaign`). Opted-out contacts, a paused account, a flow turned off or a
#   flow already running there are `skipped`.
#
# Each recipient is claimed with a conditional update, so two jobs never handle
# the same one, and nothing is done inside a long transaction (the jobs the
# outbound queue and the starter schedule must see committed rows). If the
# campaign was cancelled (or deleted) meanwhile, what was just queued or started
# is cancelled right away (Crm::Campaigns::Canceller covers the rest). A
# campaign another job marked `finished` in the meantime is not a reason to
# undo anything: that job only saw no pending recipient left.
#
# At most one delivery per recipient: a worker that dies between the claim and
# the enqueue leaves that recipient `queued`/`enrolled` without a message, and
# it is not retried.
class Crm::Campaigns::Processor
  BATCH_SIZE = 50
  START_REASON = 'campaign'.freeze
  CANCEL_REASON = 'campaign_cancelled'.freeze

  def initialize(campaign)
    @campaign = campaign
  end

  # Returns true when the campaign is still running with recipients left.
  def process_batch(limit: BATCH_SIZE)
    return false unless still_running?

    @campaign.recipients.pending.order(:id).limit(limit).pluck(:id).each do |id|
      break unless still_running?

      process(id)
    end
    finish_if_done
  end

  private

  def still_running?
    campaign_status == 'running'
  end

  def withdrawn?
    status = campaign_status
    status.nil? || status == 'cancelled'
  end

  def campaign_status
    CrmCampaign.where(id: @campaign.id).pick(:status)
  end

  def process(id)
    claimed = @campaign.kind_message? ? 'queued' : 'enrolled'
    return unless CrmCampaignRecipient.where(id: id, status: 'pending').update_all(status: claimed, updated_at: Time.current).positive? # rubocop:disable Rails/SkipsModelValidations

    recipient = CrmCampaignRecipient.includes(conversation: [:contact, :inbox]).find_by(id: id)
    return if recipient.nil?

    @campaign.kind_message? ? send_message(recipient) : enroll(recipient)
  rescue StandardError => e
    Rails.logger.warn("[Crm::Campaigns] campaign #{@campaign.id} recipient #{id} failed: #{e.class}")
    mark(id, 'failed', 'error')
  end

  def send_message(recipient)
    conversation = recipient.conversation
    content = Crm::Followups::Template.render(@campaign.content, conversation)
    return mark(recipient.id, 'skipped', 'content_blank') if content.blank?

    rows = Crm::Outbound.enqueue(conversation: conversation, content: content,
                                 source_type: CrmCampaign::OUTBOUND_SOURCE, source_id: @campaign.id)
    if rows.empty?
      mark(recipient.id, 'skipped', 'content_blank')
    elsif rows.all?(&:skipped?)
      mark(recipient.id, 'skipped', rows.first.error_code)
    elsif withdrawn?
      Crm::Outbound.cancel(source_type: CrmCampaign::OUTBOUND_SOURCE, source_id: @campaign.id, conversation: conversation)
    end
  end

  def enroll(recipient)
    conversation = recipient.conversation
    flow = @campaign.followup_flow
    reason = enroll_skip_reason(flow, conversation)
    return mark(recipient.id, 'skipped', reason) if reason

    run = Crm::Followups::Starter.start(flow: flow, conversation: conversation, reason: START_REASON, started_by: @campaign.started_by)
    return mark(recipient.id, 'skipped', flow.reload.active? ? 'already_running' : 'flow_inactive') if run.nil?

    recipient.update_columns(crm_followup_run_id: run.id, updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    Crm::Followups::Runner.new(run).cancel!(CANCEL_REASON) if withdrawn?
  end

  def enroll_skip_reason(flow, conversation)
    return 'flow_inactive' unless flow&.active? && flow.steps.present?

    stop = Crm::SendStop.blocked_reason(conversation, marketing: true)
    return stop if stop
    return 'already_running' if flow.runs.active.exists?(conversation_id: conversation.id)

    nil
  end

  def mark(id, status, error_code)
    CrmCampaignRecipient.where(id: id).update_all(status: status, error_code: error_code, updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
  end

  def finish_if_done
    return false unless still_running?
    return true if @campaign.recipients.pending.exists?

    CrmCampaign.where(id: @campaign.id, status: 'running').update_all(status: 'finished', finished_at: Time.current, updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    false
  end
end
