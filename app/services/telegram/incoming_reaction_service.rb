# The reaction of the customer to a message, in the private chat with the bot.
# https://core.telegram.org/bots/api#messagereactionupdated
class Telegram::IncomingReactionService
  pattr_initialize [:inbox!, :params!]

  def perform
    return unless update.dig(:chat, :type) == 'private' && update[:user].present?

    MessageReactions::IncomingService.new(message: message, side: :customer).perform(
      emoji: emoji, source_id: params[:update_id].to_s, reacted_at: Time.zone.at(update[:date].to_i)
    )
  end

  private

  def update
    params[:message_reaction]
  end

  # Subscribers can put more than one; the last is the newest. Custom and paid ones have no emoji to show.
  def emoji
    Array(update[:new_reaction]).filter_map { |reaction| reaction[:emoji] if reaction[:type] == 'emoji' }.last
  end

  # Telegram numbers the messages of each chat.
  def message
    inbox.messages.joins(conversation: :contact_inbox)
         .where(source_id: update[:message_id].to_s, contact_inboxes: { source_id: update.dig(:chat, :id).to_s }).min_by(&:id)
  end
end
