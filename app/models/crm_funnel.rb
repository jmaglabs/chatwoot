# == Schema Information
#
# Table name: crm_funnels
#
#  id                                :bigint           not null, primary key
#  auto_assign_conversation          :boolean          default(FALSE), not null
#  auto_assign_task                  :boolean          default(FALSE), not null
#  auto_create_tasks                 :boolean          default(FALSE), not null
#  description                       :text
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
  TEMPLATES = %w[blank sales support recruitment].freeze
  AUTOMATION_FLAGS = %w[
    auto_create_tasks auto_assign_task auto_assign_conversation
    resolve_conversation_on_task_done win_task_on_conversation_resolved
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

  before_validation :squish_name

  scope :with_automation, ->(flag) { where(flag => true) }

  def member?(user)
    return false if user.blank?

    funnel_members.exists?(user_id: user.id)
  end

  # Admins of the account always have access; agents only when they are members.
  def accessible_by?(user)
    return false if user.blank?

    account_user = account.account_users.find_by(user_id: user.id)
    return false if account_user.blank?

    account_user.administrator? || member?(user)
  end

  # Anyone who can see the funnel can own its cards. Funnels without members are
  # admin-only, so any account user is accepted there.
  def assignable_user?(user)
    return false if user.blank?

    account_user = account.account_users.find_by(user_id: user.id)
    return false if account_user.blank?
    return true if account_user.administrator? || funnel_members.none?

    member?(user)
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

  # pubsub tokens of everybody who can see the board: account admins + members.
  def realtime_tokens
    (account.administrators.pluck(:pubsub_token) + members.pluck(:pubsub_token)).compact.uniq
  end

  # Next funnel member in a stable round robin (ordered by user id).
  def next_round_robin_assignee!
    with_lock do
      candidates = members.order(:id).to_a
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

  def squish_name
    self.name = name.squish if name.present?
  end
end
