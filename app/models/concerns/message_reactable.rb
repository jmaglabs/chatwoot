# The emoji reactions of a message (MessageReaction), for the screens and the webhooks.
module MessageReactable
  extend ActiveSupport::Concern

  included do
    has_many :reactions, class_name: 'MessageReaction', dependent: :delete_all
  end

  # Removed reactions keep their row, without an emoji. A deleted message shows none.
  def reactions_data
    return [] if deleted

    reactions.select(&:emoji).sort_by { |reaction| reaction.side_before_type_cast.to_i }.map(&:push_event_data)
  end

  # For the open screens. When the channel refused a reaction of the team, whoever reacted is told why.
  def reaction_payload(change)
    data = { conversation_id: conversation.display_id, message_id: id, reactions: reactions_data }
    data[:failure] = { user_id: change['user_id'], text: change['error'] } if change['status'] == 'failed'
    data
  end
end
