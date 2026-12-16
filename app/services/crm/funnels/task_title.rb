# Default title for a card linked to a conversation: the mail subject for email
# inboxes, then the contact name, then "Conversa #<display_id>".
module Crm::Funnels::TaskTitle
  module_function

  def for(conversation)
    subject = conversation.additional_attributes.to_h['mail_subject'] if conversation.inbox&.email?
    title = subject.presence || conversation.contact&.name.presence || fallback(conversation)
    title.to_s.squish.truncate(255)
  end

  def fallback(conversation)
    label = Crm::Funnels::TemplateBuilder.portuguese?(conversation.account) ? 'Conversa' : 'Conversation'
    "#{label} ##{conversation.display_id}"
  end
end
