# == Schema Information
#
# Table name: account_users
#
#  id                       :bigint           not null, primary key
#  accepts_calls            :boolean          default(TRUE), not null
#  accepts_conversations    :boolean          default(TRUE), not null
#  active_at                :datetime
#  auto_offline             :boolean          default(TRUE), not null
#  availability             :integer          default("online"), not null
#  role                     :integer          default("agent")
#  created_at               :datetime         not null
#  updated_at               :datetime         not null
#  account_id               :bigint
#  agent_capacity_policy_id :bigint
#  custom_role_id           :bigint
#  inviter_id               :bigint
#  user_id                  :bigint
#
# Indexes
#
#  index_account_users_on_account_id                (account_id)
#  index_account_users_on_agent_capacity_policy_id  (agent_capacity_policy_id)
#  index_account_users_on_custom_role_id            (custom_role_id)
#  index_account_users_on_user_id                   (user_id)
#  uniq_user_id_per_account_id                      (account_id,user_id) UNIQUE
#

class AccountUser < ApplicationRecord
  audited associated_with: :account, only: %i[role availability user_id custom_role_id]
  include AvailabilityStatusable

  belongs_to :account
  belongs_to :user
  belongs_to :inviter, class_name: 'User', optional: true
  belongs_to :agent_capacity_policy, optional: true
  belongs_to :custom_role, optional: true

  enum :role, { agent: 0, administrator: 1 }
  enum :availability, { online: 0, offline: 1, busy: 2 }

  accepts_nested_attributes_for :account

  before_validation :clear_custom_role, if: :administrator?

  after_create_commit :notify_creation, :create_notification_setting
  after_destroy :notify_deletion, :remove_personal_canned_responses
  # After commit, so the cleanup job sees the membership already gone (see Agents::DestroyJob).
  after_destroy_commit :close_account_streams, :remove_user_from_account
  after_save :update_presence_in_redis, if: :saved_change_to_availability?
  after_commit :invalidate_filtered_unread_count_visibility, on: [:create, :destroy]
  after_update_commit :invalidate_filtered_unread_count_visibility_update, if: :filtered_unread_count_visibility_changed?
  after_update_commit :access_changed!, if: :filtered_unread_count_visibility_changed?

  validates :user_id, uniqueness: { scope: :account_id }
  validate :accepts_conversations_or_calls
  validate :custom_role_of_account, if: :custom_role_id_changed?

  def create_notification_setting
    # Removing someone clears their setting in a job, so it can still be there when they are added back.
    # Agents::DestroyJob keeps it when the user is back by the time it runs.
    setting = user.notification_settings.find_or_initialize_by(account_id: account.id)
    setting.apply_defaults
    setting.save!
  end

  def remove_user_from_account
    ::Agents::DestroyJob.perform_later(account, user)
  end

  def permissions
    return ['administrator'] if administrator?

    custom_role ? ['custom_role', *custom_role.permissions] : ['agent']
  end

  # What the person can do, by the keys of CustomRole::PERMISSIONS. Without a custom role an
  # agent has the fixed Agent access.
  def allowed?(permission)
    return true if administrator?

    (custom_role&.permissions || CustomRole::AGENT_PERMISSIONS).include?(permission)
  end

  # Everyone who can do it, for lists of people (the same rule of allowed?).
  scope :allowed, lambda { |permission|
    with_role = CustomRole.where('? = ANY (permissions)', permission).select(:id)
    people = administrator.or(agent.where(custom_role_id: with_role))
    CustomRole::AGENT_PERMISSIONS.include?(permission) ? people.or(agent.where(custom_role_id: nil)) : people
  }

  # The open screens of the person reload, so they stop showing what the new role hides.
  def access_changed!
    ActionCable.server.broadcast(user.pubsub_token, { event: 'account_user.access_changed', data: { account_id: account_id } })
  end

  def push_event_data
    {
      id: id,
      availability: availability,
      role: role,
      user_id: user_id
    }
  end

  private

  def clear_custom_role
    self.custom_role = nil
  end

  def custom_role_of_account
    return if custom_role_id.nil? || custom_role&.account_id == account_id

    errors.add(:custom_role, :invalid)
  end

  def notify_creation
    Rails.configuration.dispatcher.dispatch(AGENT_ADDED, Time.zone.now, account: account)
  end

  def notify_deletion
    Rails.configuration.dispatcher.dispatch(AGENT_REMOVED, Time.zone.now, account: account)
  end

  def remove_personal_canned_responses
    CannedResponse.personal.where(account_id: account_id, created_by_id: user_id).destroy_all
  end

  def close_account_streams
    ActionCable.server.broadcast(RoomChannel.account_user_stream(account_id, user_id), { event: 'account_user.removed' })
  end

  def update_presence_in_redis
    OnlineStatusTracker.set_status(account.id, user.id, availability)
  end

  def filtered_unread_count_visibility_changed?
    previous_changes.key?('role') || previous_changes.key?('custom_role_id')
  end

  def invalidate_filtered_unread_count_visibility
    ::Conversations::UnreadCounts::FilteredCountInvalidator.new(account).user_visibility_changed!(user_id: user_id)
  end

  def invalidate_filtered_unread_count_visibility_update
    dispatch_account_cache_invalidated if invalidate_filtered_unread_count_visibility
  end

  def dispatch_account_cache_invalidated
    Rails.configuration.dispatcher.dispatch(ACCOUNT_CACHE_INVALIDATED, Time.zone.now, account: account, cache_keys: account.cache_keys)
  end

  def accepts_conversations_or_calls
    return if accepts_conversations || accepts_calls

    errors.add(:base, I18n.t('errors.account_user.no_work_preference'))
  end
end
