# == Schema Information
#
# Table name: crm_tasks
#
#  id               :bigint           not null, primary key
#  closed_at        :datetime
#  currency         :string(3)        default("BRL"), not null
#  description      :text
#  due_at           :datetime
#  position         :integer          default(0), not null
#  priority         :integer
#  stage_entered_at :datetime         not null
#  title            :string(255)      not null
#  value_cents      :bigint
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#  account_id       :bigint           not null
#  assignee_id      :bigint
#  contact_id       :bigint
#  conversation_id  :bigint
#  created_by_id    :bigint
#  funnel_id        :bigint           not null
#  stage_id         :bigint           not null
#
# Indexes
#
#  index_crm_tasks_on_account_id                     (account_id)
#  index_crm_tasks_on_assignee_id                    (assignee_id)
#  index_crm_tasks_on_contact_id                     (contact_id)
#  index_crm_tasks_on_conversation_id                (conversation_id)
#  index_crm_tasks_on_funnel_id                      (funnel_id)
#  index_crm_tasks_on_funnel_id_and_conversation_id  (funnel_id,conversation_id) UNIQUE WHERE (conversation_id IS NOT NULL)
#  index_crm_tasks_on_stage_id_and_position          (stage_id,position)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (assignee_id => users.id) ON DELETE => nullify
#  fk_rails_...  (contact_id => contacts.id) ON DELETE => nullify
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => nullify
#  fk_rails_...  (created_by_id => users.id) ON DELETE => nullify
#  fk_rails_...  (funnel_id => crm_funnels.id) ON DELETE => cascade
#  fk_rails_...  (stage_id => crm_funnel_stages.id)
#
class CrmTask < ApplicationRecord
  include CrmTaskEvents

  PER_PAGE = 50
  # Optional sale value (Valor, R$) in cents: up to R$ 1 bilhão.
  MAX_VALUE_CENTS = 100_000_000_000

  belongs_to :account
  belongs_to :funnel, class_name: 'CrmFunnel', inverse_of: :tasks
  belongs_to :stage, class_name: 'CrmFunnelStage', inverse_of: :tasks
  belongs_to :conversation, optional: true
  belongs_to :contact, optional: true
  belongs_to :assignee, class_name: 'User', optional: true
  belongs_to :created_by, class_name: 'User', optional: true
  has_many :stage_changes, -> { order(:changed_at, :id) },
           class_name: 'CrmTaskStageChange', foreign_key: :task_id, dependent: :delete_all, inverse_of: :task

  enum :priority, { low: 0, medium: 1, high: 2, urgent: 3 }, prefix: true, validate: { allow_nil: true }

  validates :title, presence: { message: ->(*) { I18n.t('crm_funnels.errors.title_blank') } },
                    length: { maximum: 255, message: ->(*) { I18n.t('crm_funnels.errors.title_too_long') } }
  validates :description, length: { maximum: 10_000, message: ->(*) { I18n.t('crm_funnels.errors.description_too_long') } }
  validates :value_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: MAX_VALUE_CENTS,
                                          message: ->(*) { I18n.t('crm_funnels.errors.invalid_value') } },
                          allow_nil: true
  validates :conversation_id, uniqueness: { scope: :funnel_id, message: ->(*) { I18n.t('crm_funnels.errors.conversation_taken') } },
                              allow_nil: true
  validate :stage_belongs_to_funnel
  validate :records_belong_to_account
  validate :assignee_allowed, if: :will_save_change_to_assignee_id?

  before_validation :apply_defaults, on: :create
  before_validation :derive_contact, if: :will_save_change_to_conversation_id?
  before_save :track_stage_entry, if: :will_save_change_to_stage_id?
  after_save :record_stage_change, if: :saved_change_to_stage_id?

  scope :ordered, -> { order(:position, :id) }
  scope :open_tasks, -> { where(closed_at: nil) }
  # Cards now in a won stage. A card that leaves the won stage stops counting.
  scope :won, -> { joins(:stage).where(crm_funnel_stages: { kind: CrmFunnelStage.kinds[:won] }) }

  # Rewrites the positions of the given ids to 0..n-1, in the given order.
  def self.renumber!(ids)
    return if ids.blank?

    where(id: ids).update_all([+'position = array_position(ARRAY[?]::bigint[], id) - 1', ids]) # rubocop:disable Rails/SkipsModelValidations
  end

  # Saves the task inside `target_stage` at `index` (0 = top) and renumbers the
  # affected columns. The funnel row lock serialises concurrent moves.
  def place!(target_stage, index = 0)
    funnel.with_lock do
      source_stage_id = stage_id_in_database
      sibling_ids = self.class.where(stage_id: target_stage.id).where.not(id: id).ordered.pluck(:id)
      index = index.to_i.clamp(0, sibling_ids.size)
      self.stage = target_stage
      self.position = index
      save!
      self.class.renumber!(sibling_ids.insert(index, id))
      renumber_stage!(source_stage_id) if source_stage_id.present? && source_stage_id != target_stage.id
    end
    self
  end

  def remove!
    funnel.with_lock do
      destroy!
      renumber_stage!(stage_id)
    end
  end

  def open?
    closed_at.nil?
  end

  def push_event_data
    {
      id: id, funnel_id: funnel_id, stage_id: stage_id, title: title, description: description,
      priority: priority, position: position, value_cents: value_cents, currency: currency, **time_data,
      assignee: user_data(assignee), created_by: user_data(created_by),
      conversation: conversation_data, contact: contact_data
    }
  end

  def webhook_data
    {
      id: id, title: title, description: description, priority: priority, position: position, **time_data,
      assignee: assignee&.webhook_data, created_by: created_by&.webhook_data
    }
  end

  private

  def time_data
    %i[due_at stage_entered_at closed_at created_at updated_at].index_with { |attribute| self[attribute]&.iso8601 }
  end

  def renumber_stage!(target_stage_id)
    self.class.renumber!(self.class.where(stage_id: target_stage_id).ordered.pluck(:id))
  end

  def user_data(user)
    return if user.blank?

    { id: user.id, name: user.name, available_name: user.available_name, thumbnail: user.avatar_url }
  end

  def conversation_data
    return if conversation.blank?

    { id: conversation.id, display_id: conversation.display_id, inbox_id: conversation.inbox_id, status: conversation.status }
  end

  def contact_data
    return if contact.blank?

    { id: contact.id, name: contact.name, email: contact.email, phone_number: contact.phone_number, thumbnail: contact.avatar_url }
  end

  def apply_defaults
    self.account_id ||= funnel&.account_id
    self.stage_entered_at ||= Time.current
  end

  def derive_contact
    self.contact = conversation&.contact
  end

  def track_stage_entry
    now = Time.current
    self.stage_entered_at = now
    self.closed_at = stage&.closing? ? now : nil
  end

  def record_stage_change
    stage_changes.create!(
      account_id: account_id, funnel_id: funnel_id,
      from_stage_id: saved_change_to_stage_id.first, to_stage_id: stage_id,
      user: Current.user.is_a?(User) ? Current.user : nil, changed_at: stage_entered_at
    )
  end

  def stage_belongs_to_funnel
    return if stage.blank? || stage.funnel_id == funnel_id

    errors.add(:stage, I18n.t('crm_funnels.errors.stage_not_in_funnel'))
  end

  def records_belong_to_account
    errors.add(:conversation, I18n.t('crm_funnels.errors.conversation_not_found')) if conversation && conversation.account_id != account_id
    errors.add(:contact, I18n.t('crm_funnels.errors.contact_not_found')) if contact && contact.account_id != account_id
  end

  def assignee_allowed
    return if assignee_id.blank? || funnel.blank?
    return if assignee.present? && funnel.assignable_user?(assignee)

    errors.add(:assignee, I18n.t('crm_funnels.errors.assignee_not_allowed'))
  end
end
