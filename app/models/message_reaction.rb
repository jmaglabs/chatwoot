# == Schema Information
#
# Table name: message_reactions
#
#  id                :bigint           not null, primary key
#  confirmed_emoji   :string(64)
#  emoji             :string(64)
#  error             :text
#  reacted_at        :datetime
#  side              :integer          not null
#  status            :integer          default("sent"), not null
#  created_at        :datetime         not null
#  updated_at        :datetime         not null
#  account_id        :bigint           not null
#  confirmed_user_id :bigint
#  message_id        :bigint           not null
#  source_id         :string
#  user_id           :bigint
#
# Indexes
#
#  index_message_reactions_on_account_id           (account_id)
#  index_message_reactions_on_message_id_and_side  (message_id,side) UNIQUE
#  index_message_reactions_on_source_id            (source_id)
#  index_message_reactions_on_user_id              (user_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (confirmed_user_id => users.id) ON DELETE => nullify
#  fk_rails_...  (message_id => messages.id) ON DELETE => cascade
#  fk_rails_...  (user_id => users.id) ON DELETE => nullify
#

# The emoji one side (the customer or the company) has on a message. It is not a message: no bubble,
# no unread count, no reopening, no bot, automation or report. Only MessageReactions::Recorder writes here.
class MessageReaction < ApplicationRecord
  belongs_to :account
  belongs_to :message
  # Who of the team reacted. Empty for the customer and for a reaction made in the WhatsApp app of the company.
  belongs_to :user, optional: true
  belongs_to :confirmed_user, class_name: 'User', optional: true

  enum :side, { customer: 0, business: 1 }
  # pending: the channel accepted it and did not say yet whether it was sent.
  enum :status, { sent: 0, pending: 1, failed: 2 }

  def push_event_data
    { side: side, emoji: emoji, user: user && { id: user.id, name: user.available_name } }
  end
end
