# == Schema Information
#
# Table name: crm_funnels
#
#  id                                :bigint           not null, primary key
#  auto_assign_conversation          :boolean          default(FALSE), not null
#  auto_assign_task                  :boolean          default(FALSE), not null
#  auto_create_tasks                 :boolean          default(FALSE), not null
#  description                       :text
#  event_routes                      :jsonb            not null
#  name                              :string(120)      not null
#  resolve_conversation_on_task_done :boolean          default(FALSE), not null
#  template                          :string(40)
#  win_task_on_conversation_resolved :boolean          default(FALSE), not null
#  created_at                        :datetime         not null
#  updated_at                        :datetime         not null
#  account_id                        :bigint           not null
#  last_assigned_user_id             :bigint
#
class CrmFunnel < ApplicationRecord
  logs_activity name: :name, ignore: %i[last_assigned_user_id]

  TEMPLATES = %w[blank sales support recruitment].freeze
  AUTOMATION_FLAGS = %w[
    auto_create_tasks auto_assign_task auto_assign_conversation
    resolve_conversation_on_task_done win_task_on_conversation_resolved
  ].freeze
  # Events that can move the cards of a conversation to a chosen stage
  # (event_routes: { event => stage id }). See Crm::Funnels::EventRouter.
  ROUTABLE_EVENTS = %w[
    lead_received customer_replied conversation_resolved conversation_reopened
    case_opened followup_no_reply appointment_scheduled appointment_no_show
  ].freeze

  belongs_to :account
  belongs_to :last_assigned_user, class_name: 'User', optional: true

  # Order matters: tasks (and their history) go before the stages they point to.
  has_many :task_stage_changes, class_name: 'CrmTaskStageChange', foreign_key: :funnel_id, dependent: :delete_all, inverse_of: :funnel
  has_many :tasks, class_name: 'CrmTask', foreign_key: :funnel_id, dependent: :delete_all, inverse_of: :funnel
  has_many :stages, -> { order(:position, :id) }, class_name: 'CrmFunnelStage', foreign_key: :funnel_id,
                                                  dependent: :delete_all, inverse_of: :funnel
  has_many :funnel_members, class_name: 'CrmFunnelMember', foreign_key: :funnel_id, dependent: :delete_all, inverse_of: :funnel
  has_many :members, through: :funnel_members, source: :user
  has_many :funnel_inboxes, class_name: 'CrmFunnelInbox', foreign_key: :funnel_id, dependent: :delete_all, inverse_of: :funnel
  has_many :inboxes, through: :funnel_inboxes

  validates :name, presence: { message: ->(*) { I18n.t('crm_funnels.errors.name_blank') } },
                   length: { maximum: 120, message: ->(*) { I18n.t('crm_funnels.errors.name_too_long') } }
  validates :name, uniqueness: { scope: :account_id, case_sensitive: false,
                                 message: ->(*) { I18n.t('crm_funnels.errors.name_taken') } }
  validates :description, length: { maximum: 1000, message: ->(*) { I18n.t('crm_funnels.errors.description_too_long') } }
  validates :template, inclusion: { in: TEMPLATES, message: ->(*) { I18n.t('crm_funnels.errors.invalid_template') } }, allow_nil: true
  validate :event_routes_are_valid

  before_validation :squish_name

  scope :with_automation, ->(flag) { where(flag => true) }

  def member?(user)
    return false if user.blank?

    funnel_members.exists?(user_id: user.id)
  end

  # Admins and who has every funnel always see it; the others only when they are
  # members and their role opens the CRM (CrmFunnelPolicy).
  def accessible_by?(user)
    return false if user.blank?

    account_user = account.account_users.find_by(user_id: user.id)
    account_user.present? && CrmFunnelPolicy.new({ user: user, account: account, account_user: account_user }, self).show?
  end

  # Anyone who can see the funnel can own its cards. Funnels without members are
  # admin-only, so anyone who sees the CRM is accepted there.
  def assignable_user?(user)
    return false if user.blank?
    return account.account_users.allowed('crm_view').exists?(user_id: user.id) if funnel_members.none?

    accessible_by?(user)
  end

  # Keeps only the chosen routes: blank stages mean "do nothing" and are
  # dropped; numeric ids are stored as integers.
  def event_routes=(value)
    @event_routes_malformed = !(value.nil? || value.respond_to?(:each_pair))
    routes = @event_routes_malformed || value.nil? ? {} : value.to_h
    super(routes.each_with_object({}) do |(event, stage_id), result|
      result[event.to_s] = route_stage_id(stage_id) if stage_id.present?
    end)
  end

  # Stage id configured for the event, or nil.
  def route_for(event)
    stage_id = (event_routes || {})[event.to_s]
    stage_id.is_a?(Integer) ? stage_id : nil
  end

  def routes_to?(stage_id)
    (event_routes || {}).values.include?(stage_id)
  end

  def first_open_stage
    stages.find(&:open?)
  end

  def won_stage
    stages.find(&:won?)
  end

  def lost_stage
    stages.find(&:lost?)
  end

  # pubsub tokens of everybody who can see the board (accessible_by?).
  def realtime_tokens
    everywhere = User.where(id: account.account_users.allowed('crm_all_funnels').select(:user_id))
    (everywhere.pluck(:pubsub_token) + working_members.pluck(:pubsub_token)).compact.uniq
  end

  # Next funnel member in a stable round robin (ordered by user id).
  def next_round_robin_assignee!
    with_lock do
      candidates = working_members.order(:id).to_a
      return nil if candidates.empty?

      last_index = candidates.index { |user| user.id == last_assigned_user_id }
      next_user = last_index.nil? ? candidates.first : candidates[(last_index + 1) % candidates.size]
      update!(last_assigned_user: next_user)
      next_user
    end
  end

  def push_event_data
    { id: id, name: name }
  end

  private

  # The members whose role opens the CRM.
  def working_members
    members.where(id: account.account_users.allowed('crm_view').select(:user_id))
  end

  def squish_name
    self.name = name.squish if name.present?
  end

  # "12" -> 12. Anything else is kept as given so the validation reports it.
  def route_stage_id(value)
    return value if value.is_a?(Integer)

    value.is_a?(String) ? Integer(value.strip, 10, exception: false) || value : value
  end

  def event_routes_are_valid
    routes = event_routes || {}
    if @event_routes_malformed || (routes.keys - ROUTABLE_EVENTS).any?
      errors.add(:event_routes, I18n.t('crm_funnels.errors.route_event_invalid'))
      return
    end
    return if routes.empty?

    stage_ids = routes.values
    valid_ids = new_record? ? [] : CrmFunnelStage.where(funnel_id: id, id: stage_ids.grep(Integer)).pluck(:id)
    errors.add(:event_routes, I18n.t('crm_funnels.errors.route_stage_invalid')) unless (stage_ids - valid_ids).empty?
  end
end
