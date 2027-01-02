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
#  systems                  :string           default(["chat", "social"]), not null, is an Array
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
  audited associated_with: :account, only: %i[role availability user_id custom_role_id systems]
  include AvailabilityStatusable

  belongs_to :account
  belongs_to :user
  belongs_to :inviter, class_name: 'User', optional: true
  belongs_to :agent_capacity_policy, optional: true
  belongs_to :custom_role, optional: true

  enum :role, { agent: 0, administrator: 1 }
  enum :availability, { online: 0, offline: 1, busy: 2 }

  ACCESS_CHANGED_EVENT = 'account_user.access_changed'.freeze

  accepts_nested_attributes_for :account

  before_validation :clear_custom_role, if: :administrator?
  before_validation :normalize_systems

  after_create_commit :notify_creation, :create_notification_setting
  after_destroy :notify_deletion, :remove_personal_canned_responses
  # After commit, so the cleanup job sees the membership already gone (see Agents::DestroyJob).
  after_destroy_commit :close_account_streams, :remove_user_from_account
  after_save :update_presence_in_redis, if: :saved_change_to_availability?
  after_commit :invalidate_filtered_unread_count_visibility, on: [:create, :destroy]
  after_update_commit :invalidate_filtered_unread_count_visibility_update, if: :filtered_unread_count_visibility_changed?
  after_update_commit :access_changed!, if: :filtered_unread_count_visibility_changed?
  after_update_commit :systems_changed!, if: -> { previous_changes.key?('systems') }

  validates :user_id, uniqueness: { scope: :account_id }
  validate :accepts_conversations_or_calls
  validate :custom_role_of_account, if: :custom_role_id_changed?
  validate :at_least_one_system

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

  # The systems the person opens in this account (AccountSystems), of the ones the installation
  # has. An administrator has all of them.
  def system?(name)
    AccountSystems.available?(name) && (administrator? || systems.include?(name.to_s))
  end

  def open_systems
    administrator? ? AccountSystems.available : AccountSystems.available & systems
  end

  # The people who do not have the system (the same rule of system?).
  scope :without_system, lambda { |name|
    AccountSystems.available?(name) ? agent.where.not('? = ANY (account_users.systems)', name.to_s) : all
  }

  # The open screens of the person reload, so they stop showing what the new role hides.
  def access_changed!
    ActionCable.server.broadcast(user.pubsub_token, access_changed_event)
  end

  # The same, and the cable of the person starts again: what it listens to depends on the systems (RoomChannel).
  def systems_changed!
    ActionCable.server.broadcast(RoomChannel.account_user_stream(account_id, user_id), access_changed_event)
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

  def access_changed_event
    { event: ACCESS_CHANGED_EVENT, data: { account_id: account_id } }
  end

  def clear_custom_role
    self.custom_role = nil
  end

  # Known names only, in the order of AccountSystems::NAMES. Only a system the installation has
  # can be given or taken away: the others are not on the screen that gives them, so they stay as
  # the person had them.
  #
  # The list of an administrator is not a choice (they open everything, see system?): it is written
  # when the person gets the role, with what the installation has then, and is what they keep if
  # they leave it.
  def normalize_systems
    chosen = Array(systems).map(&:to_s)
    if administrator?
      chosen = new_record? || role_changed? ? AccountSystems.available | systems_out_of_reach : Array(systems_was)
    elsif systems_changed?
      chosen = (chosen & AccountSystems.available) | systems_out_of_reach
    end
    self.systems = AccountSystems::NAMES & chosen
  end

  def systems_out_of_reach
    Array(systems_was) - AccountSystems.available
  end

  # A new list needs one system the installation has. A list nobody touched stays valid, even if
  # the installation lost its only system since then.
  def at_least_one_system
    chosen = systems_changed? ? systems & AccountSystems.available : systems
    errors.add(:base, I18n.t('errors.account_systems.required')) if chosen.empty?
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
