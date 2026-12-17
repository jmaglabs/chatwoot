# Contact and conversation of a call in a "Ligação (Twilio)" inbox.
#
#   TwilioVoice::ConversationResolver.new(inbox: inbox, number: '+5511…', contact: contact, conversation: conv).perform
#   # => [contact, conversation]
#
# The call is logged in the voice inbox: the given conversation when it belongs to it; otherwise the
# contact's last conversation there (only open ones, unless the inbox keeps a single conversation),
# or a new one. A number without a contact gets one (found by phone or created), like an incoming SMS.
class TwilioVoice::ConversationResolver
  def initialize(inbox:, number:, contact: nil, conversation: nil, name: nil)
    @inbox = inbox
    @number = number
    @contact = contact
    @conversation = conversation
    @name = name
  end

  def perform
    return [@conversation.contact, @conversation] if @conversation&.inbox_id == @inbox.id

    contact_inbox = find_or_create_contact_inbox
    [contact_inbox.contact, existing_conversation(contact_inbox) || create_conversation(contact_inbox)]
  end

  private

  def find_or_create_contact_inbox
    if @contact
      ContactInboxBuilder.new(contact: @contact, inbox: @inbox, source_id: @number).perform
    else
      ContactInboxWithContactBuilder.new(
        inbox: @inbox, source_id: @number,
        contact_attributes: { name: @name.presence || @number, phone_number: valid_phone }
      ).perform
    end
  end

  def valid_phone
    @number if Channel::TwilioVoice::E164.match?(@number.to_s)
  end

  def existing_conversation(contact_inbox)
    scope = contact_inbox.conversations.order(:id)
    return scope.last if @inbox.lock_to_single_conversation?

    scope.where.not(status: :resolved).last
  end

  def create_conversation(contact_inbox)
    Conversation.create!(account_id: @inbox.account_id, inbox_id: @inbox.id, contact_id: contact_inbox.contact_id,
                         contact_inbox_id: contact_inbox.id)
  end
end
