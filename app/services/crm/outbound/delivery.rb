# Delivers one queued bubble, once. Called by Crm::OutboundDeliveryJob.
#
# Under the inbox guard lock and the row lock it:
# - ignores rows that are no longer queued or that were moved to later, and the
#   ones of a paused follow-up (the sweep delivers them after it is resumed);
# - skips (status skipped + error_code) when the account is paused, the module
#   that queued it is off for the account (error_code `module_disabled`: see
#   AccountModules::OUTBOUND_SOURCES; turning the module back on does not resend
#   it), the contact opted out (campaigns: also of marketing only), the
#   conversation is gone, the inbox cannot send to it any more, (AI answers) a person took the conversation or (campaigns) the
#   campaign was cancelled (a skipped bubble is never sent later);
# - waits for older queued bubbles of the same conversation, so they keep order;
# - checks the guard again: outside the window or over a cap it reschedules,
#   it never drops the bubble;
# - otherwise creates the outgoing message like Chatwoot automations do and
#   marks the row as sent.
class Crm::Outbound::Delivery
  EARLY_TOLERANCE = 5.seconds
  ORDER_RETRY = 2.seconds

  attr_reader :retry_at

  # Why this inbox cannot send a free text message to this conversation now,
  # or nil. Also asked before someone writes an answer (Crm::SupportCases).
  def self.inbox_skip_reason(conversation)
    channel = conversation.inbox&.channel
    return 'inbox_missing' if channel.nil?
    return 'inbox_disconnected' if channel.try(:reauthorization_required?)
    return 'contact_blocked' if conversation.contact&.blocked?

    'messaging_window_closed' unless conversation.can_reply?
  end

  def initialize(outbound_id)
    @outbound_id = outbound_id
  end

  # Returns the row (reloaded) or nil when it does not exist.
  def perform
    inbox_id = CrmOutboundMessage.where(id: @outbound_id).pick(:inbox_id)
    return if inbox_id.nil?

    CrmOutboundMessage.transaction do
      @guard = CrmSendGuard.lock.find_by(inbox_id: inbox_id)
      @outbound = CrmOutboundMessage.lock.find_by(id: @outbound_id)
      process if @outbound&.queued? && due?
    end
    Crm::OutboundDeliveryJob.set(wait_until: retry_at).perform_later(@outbound_id) if retry_at
    @outbound
  rescue ActiveRecord::RecordInvalid => e
    fail!(e)
  end

  private

  def now
    @now ||= Time.current
  end

  def due?
    @outbound.scheduled_at <= now + EARLY_TOLERANCE && !@outbound.held?
  end

  def process
    reason = skip_reason
    return skip!(reason) if reason

    blocker = older_queued_bubble
    return reschedule!([blocker.scheduled_at, now].max + ORDER_RETRY) if blocker
    return reschedule!(next_allowed_time) if @guard&.enabled? && !scheduler.allowed_now?

    deliver!
  end

  # The account pause and the contact opt-out (Crm::SendStop) are checked
  # again here: they may have been turned on after the bubble was queued.
  def skip_reason
    account_skip_reason || conversation_skip_reason
  end

  def account_skip_reason
    return Crm::SendStop::ACCOUNT_PAUSED if CrmSendSetting.paused?(@outbound.account_id)

    AccountModules::DISABLED_CODE if module_disabled?
  end

  def conversation_skip_reason
    conversation = @outbound.conversation
    return 'conversation_missing' if conversation.nil?
    return 'inbox_changed' if conversation.inbox_id != @outbound.inbox_id

    marketing = Crm::SendStop.marketing?(@outbound.source_type, @outbound.source_id)
    stop_reason = Crm::SendStop.blocked_reason(conversation, marketing: marketing)
    return stop_reason if stop_reason

    inbox_skip_reason(conversation) || source_skip_reason(conversation) || ai_skip_reason(conversation)
  end

  # An approved WhatsApp template goes out of the 24 hours too.
  def inbox_skip_reason(conversation)
    reason = self.class.inbox_skip_reason(conversation)
    reason unless reason == 'messaging_window_closed' && payload.key?('template_params')
  end

  def source_skip_reason(conversation)
    case @outbound.source_type
    when 'followup' then followup_skip_reason(conversation)
    when CrmCampaign::OUTBOUND_SOURCE then campaign_skip_reason
    when Crm::Chatbots::OUTBOUND_SOURCE then Crm::Chatbots.delivery_skip_reason(@outbound, conversation)
    end
  end

  # What a cancelled (or deleted) funnel campaign left in the queue never goes out.
  def campaign_skip_reason
    status = CrmCampaign.where(id: @outbound.source_id, account_id: @outbound.account_id).pick(:status)
    'campaign_cancelled' if status.nil? || status == 'cancelled'
  end

  def module_disabled?
    name = AccountModules.outbound_module(@outbound.source_type)
    name.present? && !AccountModules.enabled?(@outbound.account, name)
  end

  # An AI answer waits in the queue (debounce, window, interval): a person may
  # have taken the conversation in the meantime.
  def ai_skip_reason(conversation)
    case @outbound.source_type
    when *Crm::AiAgents::WAITING_SOURCES then Crm::AiAgents.delivery_skip_reason(conversation)
    when Crm::AiAgents::HANDOFF_SOURCE then (Crm::AiAgents::StillWaiting.delivery_skip_reason(conversation) if still_waiting?)
    when Crm::SupportCases::OUTBOUND_SOURCE then Crm::SupportCases.outbound_skip_reason(@outbound, conversation)
    end
  end

  # The reply job may still be behind this delivery in the queue.
  def followup_skip_reason(conversation)
    run = CrmFollowupRun.active.find_by(id: @outbound.source_id, account_id: @outbound.account_id, conversation_id: conversation.id)
    return 'flow_inactive' unless run&.flow&.active?
    return Crm::SendStop::UNWANTED_CONTACT if run.unwanted_contact?
    return unless run.flow.stop_on_reply

    'customer_replied' if customer_replied?(run, conversation)
  end

  def customer_replied?(run, conversation)
    classified = run.state_value('classified_at')
    since = classified ? Time.zone.parse(classified) + Crm::Followups::Runner::REPLY_BURST_WINDOW : run.created_at
    conversation.messages.incoming.exists?(private: false, created_at: since..)
  end

  def older_queued_bubble
    CrmOutboundMessage.queued.not_held
                      .where(conversation_id: @outbound.conversation_id)
                      .where('crm_outbound_messages.id < ?', @outbound.id)
                      .order(:id)
                      .first
  end

  def scheduler
    @scheduler ||= Crm::Outbound::Scheduler.new(@guard, now: now, exclude_id: @outbound.id)
  end

  def next_allowed_time
    [scheduler.delivery_time, now].max
  end

  def payload
    @outbound.payload || {}
  end

  def still_waiting?
    payload[Crm::AiAgents::StillWaiting::PAYLOAD_KEY] == true
  end

  # A file that is gone: the text still goes, alone; without text nothing goes.
  def deliver!
    blob = attachment_blob
    return skip!('media_missing') if payload['attachment'] && blob.nil? && @outbound.content.blank?

    message = @outbound.conversation.messages.new(message_attributes)
    if blob
      message.attachments.new(account_id: @outbound.account_id, file_type: Crm::Chatbots::Media.file_type(blob.content_type) || 'file', file: blob,
                              meta: attachment_meta(blob))
    end
    # The customer still waits for a person after being told so.
    message.preserve_waiting_since = still_waiting?
    message.machine_written = machine_written?
    message.save!
    @outbound.update!(status: :sent, sent_at: Time.current, message: message, error_code: nil)
  end

  def message_attributes
    {
      message_type: :outgoing,
      account_id: @outbound.account_id,
      inbox_id: @outbound.inbox_id,
      content: @outbound.content.presence,
      sender: @outbound.sender,
      content_type: payload['content_type'] || 'text',
      content_attributes: { 'crm_outbound_id' => @outbound.id, 'items' => payload['items'],
                            Crm::AiAgents::StillWaiting::PAYLOAD_KEY => (true if still_waiting?) }.compact,
      additional_attributes: payload['template_params'] ? { 'template_params' => payload['template_params'] } : {}
    }
  end

  # An AI answer is not a template. Other AI texts say so in their payload (see Crm::Outbound.enqueue).
  def machine_written?
    @outbound.source_type == Crm::AiAgents::OUTBOUND_SOURCE || payload['machine_written'] == true
  end

  # An Ogg audio of an AI answer (Respostas em áudio) goes as a voice message on WhatsApp.
  def attachment_meta(blob)
    payload['attachment']['voice'] == true && blob.content_type == 'audio/ogg' ? { 'is_voice_message' => true } : {}
  end

  # Only a file of this account (AccountBlobFinder).
  def attachment_blob
    return unless payload['attachment'].is_a?(Hash)

    blob = ActiveStorage::Blob.find_by(id: payload['attachment']['blob_id'])
    blob if blob && AccountBlobFinder.new(@outbound.account).accessible?(blob)
  end

  def reschedule!(time)
    @outbound.update!(scheduled_at: time)
    @retry_at = time
  end

  def skip!(reason)
    @outbound.update!(status: :skipped, error_code: reason)
  end

  def fail!(error)
    Rails.logger.warn("[Crm::Outbound] bubble #{@outbound_id} failed: #{error.message}")
    CrmOutboundMessage.queued.where(id: @outbound_id)
                      .update_all(status: CrmOutboundMessage.statuses[:failed], error_code: 'message_invalid', updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    CrmOutboundMessage.find_by(id: @outbound_id)
  end
end
