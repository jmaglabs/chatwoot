# The reactions in the webhooks of WhatsApp: the ones of the customer, the ones the company makes in the
# WhatsApp Business app (outgoing_echo) and the status of the ones sent from here.
#
# A reaction is never a message: it creates no contact or conversation, and does not open the 24 hours.
# https://developers.facebook.com/documentation/business-messaging/whatsapp/webhooks/reference/messages/reaction
class Whatsapp::IncomingReactionService
  pattr_initialize [:inbox!, { outgoing_echo: false }]

  def receive(payload)
    message = target(payload.dig(:reaction, :message_id))
    return if message.nil? || message.conversation.contact.blocked?

    # A repeated webhook of a reaction already changed in the same second would bring it back.
    lock = Whatsapp::MessageDedupLock.new(payload[:id])
    return unless lock.acquire!

    begin
      recorder(message, outgoing_echo ? :business : :customer).received(
        # Meta leaves the emoji out when the customer removes the reaction.
        emoji: payload.dig(:reaction, :emoji).presence, source_id: payload[:id], reacted_at: Time.zone.at(payload[:timestamp].to_i)
      )
    rescue StandardError
      lock.release!
      raise
    end
  end

  # Only "sent" and "failed" come for a reaction. Any other id is a message this installation does not have.
  def update_status(status)
    return if status[:id].blank?

    reaction = MessageReaction.business.find_by(source_id: status[:id], account_id: inbox.account_id)
    return if reaction.nil? || reaction.message.inbox_id != inbox.id

    recorder = recorder(reaction.message, :business)
    return recorder.confirm(status[:id]) unless status[:status] == 'failed'

    recorder.fail(status[:id], error_text(status))
  end

  private

  def recorder(message, side)
    MessageReactions::Recorder.new(message: message, side: side)
  end

  def target(source_id)
    return if source_id.blank?

    inbox.messages.where(source_id: source_id).min_by(&:id)
  end

  def error_text(status)
    error = Whatsapp::MetaError.new(status[:errors].try(:first).to_h.stringify_keys)
    Whatsapp::ReactionErrorText.text(inbox.channel, error, locale: inbox.account.locale)
  end
end
