# Reactions of the WhatsApp webhooks. They are no messages: nothing of the message flow runs for them.
module Whatsapp::IncomingReactionHandler
  private

  def reaction?
    message_type == 'reaction'
  end

  def receive_reaction
    reaction_service.receive(messages_data.first)
  end

  # A status whose id is of no message may be of a reaction the team sent.
  def update_reaction_status(status)
    reaction_service.update_status(status)
  end

  def reaction_service
    Whatsapp::IncomingReactionService.new(inbox: inbox, outgoing_echo: outgoing_echo)
  end
end
