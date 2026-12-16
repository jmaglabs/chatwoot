# Account-wide mailbox placement of an email thread. Threads without a state
# live in their normal folders; spam and trash never delete anything.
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
