# Account-wide mailbox placement of an email thread. Threads without a state
# live in their normal folders; spam and trash never delete anything.
# == Schema Information
#
# Table name: mailbox_thread_states
#
#  id              :bigint           not null, primary key
#  folder          :string           not null
#  moved_at        :datetime         not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#  conversation_id :bigint           not null
#  moved_by_id     :bigint
#
# Indexes
#
#  index_mailbox_thread_states_on_account_id_and_folder  (account_id,folder)
#  index_mailbox_thread_states_on_conversation_id        (conversation_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => cascade
#  fk_rails_...  (moved_by_id => users.id) ON DELETE => nullify
#
class MailboxThreadState < ApplicationRecord
  FOLDERS = %w[spam trash].freeze

  belongs_to :account
  belongs_to :conversation
  belongs_to :moved_by, class_name: 'User', optional: true

  before_validation :set_defaults

  validates :folder, inclusion: { in: FOLDERS }
  validates :conversation_id, uniqueness: true
  validates :moved_at, presence: true
  validate :conversation_belongs_to_account

  scope :in_folder, ->(folder) { where(folder: folder) }

  def self.move!(conversation:, folder:, user: nil)
    state = find_or_initialize_by(conversation_id: conversation.id)
    state.update!(account_id: conversation.account_id, folder: folder, moved_by: user, moved_at: Time.current)
    state
  rescue ActiveRecord::RecordNotUnique
    retry
  end

  private

  def set_defaults
    self.account_id ||= conversation&.account_id
    self.moved_at ||= Time.current
  end

  def conversation_belongs_to_account
    return if conversation.blank? || conversation.account_id == account_id

    errors.add(:conversation, :invalid)
  end
end
