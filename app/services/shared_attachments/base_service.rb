# Checks shared by every location or contact send. The message goes out like any
# other (SendReplyJob), so failures, retry and send blocks are the common ones.
class SharedAttachments::BaseService
  def initialize(conversation:, user: nil, params: {})
    @conversation = conversation
    @user = user
    @params = params.to_h.with_indifferent_access
  end

  # What the modals need before sending.
  def self.status(conversation)
    new(conversation: conversation).status
  end

  def status
    { can_reply: @conversation.can_reply?, kinds: kinds, contact_extras: contact_extras, blocked_reason: blocked_reason }
  end

  private

  def kinds
    @kinds ||= SharedAttachments.kinds_for(@conversation.inbox)
  end

  def contact_extras
    SharedAttachments.contact_extras_for(@conversation.inbox)
  end

  def ensure_sendable!(kind)
    raise_error('not_supported') unless kinds.include?(kind)
    raise_error('outside_window') unless @conversation.can_reply?
    reason = blocked_reason
    raise_error(reason) if reason
  end

  # "Freios de envio": emergency pause of the account and sending hours of the inbox.
  def blocked_reason
    return 'account_paused' if CrmSendSetting.paused?(@conversation.account_id)

    guard = @conversation.inbox.crm_send_guard
    return if guard.blank? || !guard.enabled?

    'outside_hours' unless Crm::Outbound::Scheduler.new(guard).window_open?(Time.current)
  end

  def create_message!(attachment)
    message = @conversation.messages.build(
      account_id: @conversation.account_id, inbox_id: @conversation.inbox_id, message_type: :outgoing, sender: @user
    )
    message.attachments.build(account_id: @conversation.account_id, **attachment)
    message.save!
    message
  end

  def raise_error(key, **)
    raise SharedAttachments::Error, I18n.t("shared_attachments.errors.#{key}", **)
  end
end
