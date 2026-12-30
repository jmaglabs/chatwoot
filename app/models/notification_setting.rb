# == Schema Information
#
# Table name: notification_settings
#
#  id          :bigint           not null, primary key
#  email_flags :integer          default(0), not null
#  push_flags  :integer          default(0), not null
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#  account_id  :integer
#  user_id     :integer
#
# Indexes
#
#  by_account_user  (account_id,user_id) UNIQUE
#

class NotificationSetting < ApplicationRecord
  # used for single column multi flags
  include FlagShihTzu

  belongs_to :account
  belongs_to :user

  DEFAULT_QUERY_SETTING = {
    flag_query_mode: :bit_operator,
    check_for_column: false
  }.freeze

  EMAIL_NOTIFICATION_FLAGS = ::Notification::NOTIFICATION_TYPES.transform_keys { |key| "email_#{key}".to_sym }.invert.freeze
  PUSH_NOTIFICATION_FLAGS = ::Notification::NOTIFICATION_TYPES.transform_keys { |key| "push_#{key}".to_sym }.invert.freeze

  has_flags EMAIL_NOTIFICATION_FLAGS.merge(column: 'email_flags').merge(DEFAULT_QUERY_SETTING)
  has_flags PUSH_NOTIFICATION_FLAGS.merge(column: 'push_flags').merge(DEFAULT_QUERY_SETTING)

  # What a new member gets: assignment, a colleague taking their conversation or inviting them to one ("Só o
  # atribuído responde", ConversationAttendanceNotice), plus the cases the AI opens for the team (Crm::SupportCases::NotifyTeamJob).
  DEFAULT_EMAIL_FLAGS = %i[
    email_conversation_assignment email_conversation_taken_over email_conversation_invite
    email_support_case_opened email_support_case_stale
  ].freeze
  DEFAULT_PUSH_FLAGS = %i[
    push_conversation_assignment push_conversation_taken_over push_conversation_invite
    push_support_case_opened push_support_case_stale
  ].freeze

  # The member's setting in the account, created with the defaults when it is missing (old data, or a removal job
  # that ran after the user was added back). Nil when the user does not belong to the account any more.
  def self.for_member(user, account)
    user.notification_settings.find_by(account_id: account.id) || create_default_for(user, account)
  end

  def self.create_default_for(user, account)
    return unless AccountUser.exists?(account_id: account.id, user_id: user.id)

    transaction(requires_new: true) do
      setting = new(user: user, account: account)
      setting.apply_defaults
      setting.save!
      setting
    end
  rescue ActiveRecord::RecordNotUnique
    user.notification_settings.find_by(account_id: account.id)
  end

  def apply_defaults
    self.selected_email_flags = DEFAULT_EMAIL_FLAGS
    self.selected_push_flags = DEFAULT_PUSH_FLAGS
  end
end
