# The only place that changes a MessageReaction. One change at a time per message and side, so repeated,
# late or simultaneous reactions end in the same state, and each visible change is announced once.
#
# The announcement is an event of its own (message.reaction_updated), which only the open screens and the
# account webhooks listen to: a reaction starts no bot, automation, macro, follow-up, survey or report.
class MessageReactions::Recorder
  include Events::Types

  pattr_initialize [:message!, :side!]

  # A reaction already made in the channel, by the customer or in the app of the company.
  # emoji nil: the reaction was removed.
  def received(emoji:, source_id:, reacted_at:)
    change do |reaction|
      next if reaction.source_id == source_id || older?(reaction, reacted_at) || own_echo?(reaction, emoji)

      reaction.assign_attributes(emoji: emoji, confirmed_emoji: emoji, user: nil, confirmed_user: nil,
                                 status: :sent, error: nil, source_id: source_id, reacted_at: reacted_at)
    end
  end

  # A reaction made here. The block delivers it and returns its id in the channel, if it has one; when it raises,
  # nothing changes. status: :pending when the channel still has to say whether it was sent.
  def send_out(emoji:, user:, status: :pending)
    change do |reaction|
      next if reaction.emoji == emoji

      source_id = yield
      reaction.assign_attributes(emoji: emoji, user: user, status: status, error: nil, source_id: source_id, reacted_at: Time.current)
      reaction.assign_attributes(confirmed_emoji: emoji, confirmed_user: user) if reaction.sent?
    end
  end

  def confirm(source_id)
    change do |reaction|
      next unless reaction.pending? && reaction.source_id == source_id

      reaction.assign_attributes(status: :sent, confirmed_emoji: reaction.emoji, confirmed_user: reaction.user)
    end
  end

  # The channel gave up on a reaction it had accepted: back to the last one the customer has.
  def fail(source_id, error)
    change do |reaction|
      next if reaction.failed? || reaction.source_id != source_id

      # Refused after it was confirmed: the customer has none.
      reaction.assign_attributes(confirmed_emoji: nil, confirmed_user: nil) if reaction.sent?
      reaction.assign_attributes(status: :failed, error: error, emoji: reaction.confirmed_emoji, user: reaction.confirmed_user)
    end
  end

  private

  def change
    reaction = MessageReaction.find_or_create_by!(account_id: message.account_id, message_id: message.id, side: side)
    announcement = reaction.with_lock do
      yield reaction
      next unless reaction.changed?

      changes = reaction.changes
      reaction.save!
      describe(reaction, changes) if changes.key?('emoji') || changes.dig('status', 1) == 'failed'
    end
    announce(announcement) if announcement
    reaction
  end

  # The time of the channel comes in whole seconds.
  def older?(reaction, reacted_at)
    reaction.reacted_at.present? && reacted_at.to_i < reaction.reacted_at.to_i
  end

  # The reaction of someone of the team coming back from a channel that gave it no id when it was sent.
  def own_echo?(reaction, emoji)
    reaction.user_id.present? && reaction.sent? && reaction.source_id.nil? && reaction.emoji == emoji
  end

  # Who acted: on a failure, the one whose reaction did not get there, not the one it goes back to.
  def describe(reaction, changes)
    before, = changes['emoji'] || [reaction.emoji]
    author_id = reaction.failed? && changes.key?('user_id') ? changes['user_id'].first : reaction.user_id
    {
      'action' => action(before, reaction.emoji), 'emoji' => reaction.emoji, 'previous_emoji' => before, 'side' => reaction.side,
      'status' => reaction.status, 'error' => reaction.error, 'source_id' => reaction.source_id, 'user_id' => author_id,
      'reacted_at' => reaction.reacted_at&.iso8601
    }
  end

  def announce(change)
    message.reactions.reset
    ActiveRecord.after_all_transactions_commit do
      Rails.configuration.dispatcher.dispatch(MESSAGE_REACTION_UPDATED, Time.zone.now, message: message, change: change)
    end
  end

  def action(before, after)
    return 'removed' if after.nil?

    before.nil? ? 'added' : 'changed'
  end
end
