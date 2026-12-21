# == Schema Information
#
# Table name: conversation_reminders
#
#  id               :bigint           not null, primary key
#  armed_at         :datetime         not null
#  cancel_on_reply  :boolean          default(FALSE), not null
#  cancelled_reason :string(40)
#  completed_at     :datetime
#  note             :text
#  notified_at      :datetime
#  remind_at        :datetime         not null
#  status           :integer          default("scheduled"), not null
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#  account_id       :bigint           not null
#  conversation_id  :bigint           not null
#  created_by_id    :bigint
#  user_id          :bigint           not null
#
# Indexes
#
#  idx_on_account_id_created_by_id_status_d235ddbc4a           (account_id,created_by_id,status)
#  idx_on_account_id_user_id_status_remind_at_c511e2ac27       (account_id,user_id,status,remind_at)
#  index_conversation_reminders_on_conversation_id_and_status  (conversation_id,status)
#  index_conversation_reminders_on_status_and_remind_at        (status,remind_at)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => cascade
#  fk_rails_...  (created_by_id => users.id) ON DELETE => nullify
#  fk_rails_...  (user_id => users.id) ON DELETE => cascade
#

class ConversationReminder < ApplicationRecord
  MIN_LEAD_TIME = 1.minute
  MAX_LEAD_TIME = 366.days
  MAX_NOTE_LENGTH = 500
  MAX_PENDING_PER_CONVERSATION = 50
  PENDING_STATUSES = %w[scheduled notified].freeze
  FINISHED_STATUSES = %w[done cancelled].freeze
  CANCELLED_REASONS = %w[customer_replied no_access].freeze

  belongs_to :account
  belongs_to :conversation
  belongs_to :user
  belongs_to :created_by, class_name: 'User', optional: true

  has_many :notifications, as: :secondary_actor, dependent: :destroy

  enum :status, { scheduled: 0, notified: 1, done: 2, cancelled: 3 }

  scope :pending, -> { where(status: PENDING_STATUSES) }
  scope :finished, -> { where(status: FINISHED_STATUSES) }
  scope :visible_pending_for, lambda { |user_id|
    where(user_id: user_id, status: PENDING_STATUSES).order(:remind_at, :id)
  }
  scope :finished_for, lambda { |user_id|
    where(user_id: user_id, status: FINISHED_STATUSES).order(updated_at: :desc, id: :desc)
  }

  validates :remind_at, presence: true
  validates :note, length: { maximum: MAX_NOTE_LENGTH }, allow_blank: true
  validates :status, :armed_at, presence: true
  validate :remind_at_within_window, if: :remind_at_required_or_changed?
  validate :target_user_can_see_conversation, if: :target_or_conversation_changed?
  validate :pending_limit_not_exceeded, if: :pending_limit_check_needed?

  before_update :reset_for_reschedule, if: :will_save_change_to_remind_at?

  def pending?
    PENDING_STATUSES.include?(status)
  end

  def manageable_by?(actor, account_user = nil)
    return false if actor.blank?

    created_by_id == actor.id || user_id == actor.id || account_user&.administrator? == true
  end

  def push_event_data
    {
      id: id,
      note: note,
      remind_at: remind_at,
      status: status,
      user: user&.push_event_data,
      created_by: created_by&.push_event_data
    }
  end

  private

  def remind_at_required_or_changed?
    return false if remind_at.blank?

    new_record? || will_save_change_to_remind_at?
  end

  def remind_at_within_window
    now = Time.current
    if remind_at < now + MIN_LEAD_TIME
      errors.add(:base, I18n.t('errors.conversation_reminder.remind_at_too_soon'))
    elsif remind_at > now + MAX_LEAD_TIME
      errors.add(:base, I18n.t('errors.conversation_reminder.remind_at_too_far'))
    end
  end

  def target_or_conversation_changed?
    new_record? || will_save_change_to_user_id? || will_save_change_to_conversation_id? || will_save_change_to_account_id?
  end

  def target_user_can_see_conversation
    return if target_user_can_see_conversation?

    errors.add(:base, I18n.t('errors.conversation_reminder.user_without_access'))
  end

  def target_user_can_see_conversation?
    return false unless user.instance_of?(User) && conversation.present? && account_id.present?

    account_user = AccountUser.find_by(account_id: account_id, user_id: user_id)
    return false if account_user.blank?

    ConversationPolicy.new(
      { user: user, account: account, account_user: account_user },
      conversation
    ).show?
  end

  def pending_limit_check_needed?
    return false unless pending?

    new_record? || will_save_change_to_status? || will_save_change_to_conversation_id?
  end

  def pending_limit_not_exceeded
    existing = ConversationReminder.pending.where(conversation_id: conversation_id)
    existing = existing.where.not(id: id) if persisted?
    return if existing.count < MAX_PENDING_PER_CONVERSATION

    errors.add(:base, I18n.t('errors.conversation_reminder.pending_limit'))
  end

  def reset_for_reschedule
    self.status = :scheduled
    self.notified_at = nil
    self.armed_at = Time.current
  end
end
