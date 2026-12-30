# == Schema Information
#
# Table name: conversation_co_assignees
#
#  id              :bigint           not null, primary key
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#  conversation_id :bigint           not null
#  created_by_id   :bigint
#  user_id         :bigint           not null
#
# Indexes
#
#  index_conversation_co_assignees_on_account_id_and_user_id       (account_id,user_id)
#  index_conversation_co_assignees_on_conversation_id_and_user_id  (conversation_id,user_id) UNIQUE
#  index_conversation_co_assignees_on_user_id                      (user_id)
#

# A person who also answers a conversation, next to its assignee ("Também
# atendem"): they accepted an invitation (Conversations::Invitations) or had
# their conversation taken over. The assignee stays in
# conversations.assignee_id and is who transfers it and invites others; these
# people answer the customer (Conversations::ReplyRule) until they leave, are
# taken out, or the conversation goes to one of them (who becomes the assignee)
# or to nobody (AttendanceHandler).
class ConversationCoAssignee < ApplicationRecord
  belongs_to :account
  belongs_to :conversation
  belongs_to :user
  belongs_to :created_by, class_name: 'User', optional: true

  validates :user_id, uniqueness: { scope: :conversation_id }
  validate :ensure_inbox_access

  before_validation :ensure_account_id

  private

  def ensure_account_id
    self.account_id = conversation&.account_id
  end

  def ensure_inbox_access
    errors.add(:user, 'must have inbox access') if conversation && conversation.inbox.assignable_agents.exclude?(user)
  end
end
