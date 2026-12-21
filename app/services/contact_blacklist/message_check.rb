# Why a message must not reach the customer, as a text for the team, or nil when it may go out.
#
# Private notes, activities, calls that already happened and copies of what was
# already sent outside (from the phone or the native app) are not a delivery.
class ContactBlacklist::MessageCheck
  RECIPIENT_FIELDS = %w[to_emails cc_emails bcc_emails].freeze

  def initialize(message)
    @message = message
  end

  def error
    return if !delivery? || sent_outside?
    return ContactBlacklist.text(@message.account, 'errors.message') if !forwarded? && ContactBlacklist.blocked?(@message.conversation&.contact)

    emails = ContactBlacklist.blocked_emails(@message.account, recipients)
    ContactBlacklist.text(@message.account, 'errors.recipients', emails: emails.to_sentence) if emails.any?
  end

  private

  def delivery?
    (@message.outgoing? || @message.template?) && !@message.private? && !@message.voice_call?
  end

  # The channel already has it: it is never sent again from here. In the website
  # and API inboxes nothing is sent outside first: the customer reads it here.
  def sent_outside?
    return false if @message.inbox&.web_widget? || @message.inbox&.api?

    @message.source_id.present?
  end

  # A forwarded email goes to third parties, not to the contact.
  def forwarded?
    @message.forwarded? && recipients.any?
  end

  def recipients
    @recipients ||= @message.content_attributes.values_at(*RECIPIENT_FIELDS).flatten.compact_blank
  end
end
