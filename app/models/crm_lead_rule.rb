# == Schema Information
#
# Table name: crm_lead_rules
#
#  id               :bigint           not null, primary key
#  active           :boolean          default(FALSE), not null
#  any_lead_source  :boolean          default(FALSE), not null
#  condition_type   :string(20)       not null
#  keyword          :string(255)
#  name             :string(120)      not null
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#  account_id       :bigint           not null
#  assignee_id      :bigint
#  funnel_id        :bigint
#  inbox_id         :bigint
#  label_id         :bigint
#  lead_source_id   :bigint
#  stage_id         :bigint
#  target_inbox_id  :bigint
#  whatsapp_flow_id :bigint
#
# Indexes
#
#  index_crm_lead_rules_on_account_id_and_lower_name  (account_id, lower((name)::text)) UNIQUE
#  index_crm_lead_rules_on_assignee_id                (assignee_id)
#  index_crm_lead_rules_on_funnel_id                  (funnel_id)
#  index_crm_lead_rules_on_inbox_id                   (inbox_id)
#  index_crm_lead_rules_on_label_id                   (label_id)
#  index_crm_lead_rules_on_lead_source_id             (lead_source_id)
#  index_crm_lead_rules_on_stage_id                   (stage_id)
#  index_crm_lead_rules_on_target_inbox_id            (target_inbox_id)
#  index_crm_lead_rules_on_whatsapp_flow_id           (whatsapp_flow_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (assignee_id => users.id) ON DELETE => nullify
#  fk_rails_...  (funnel_id => crm_funnels.id) ON DELETE => nullify
#  fk_rails_...  (inbox_id => inboxes.id) ON DELETE => nullify
#  fk_rails_...  (label_id => labels.id) ON DELETE => nullify
#  fk_rails_...  (lead_source_id => crm_lead_sources.id) ON DELETE => nullify
#  fk_rails_...  (stage_id => crm_funnel_stages.id) ON DELETE => nullify
#  fk_rails_...  (target_inbox_id => inboxes.id) ON DELETE => nullify
#  fk_rails_...  (whatsapp_flow_id => whatsapp_flows.id) ON DELETE => nullify
#
# Actions, all optional: a card in the funnel stage (with the assignee, or the
# funnel round robin), and a conversation opened in target_inbox without any
# message sent to the customer. Lead sources only receive the lead; what
# happens next is always set here.
class CrmLeadRule < ApplicationRecord
  CONDITION_TYPES = %w[whatsapp_ad inbox label lead_source first_message whatsapp_flow].freeze
  # Field each condition needs; the others are cleared on save.
  CONDITION_FIELDS = { 'inbox' => :inbox_id, 'label' => :label_id, 'lead_source' => :lead_source_id, 'first_message' => :keyword,
                       'whatsapp_flow' => :whatsapp_flow_id }.freeze

  belongs_to :account
  belongs_to :inbox, optional: true
  belongs_to :label, optional: true
  belongs_to :lead_source, class_name: 'CrmLeadSource', optional: true
  belongs_to :funnel, class_name: 'CrmFunnel', optional: true
  belongs_to :stage, class_name: 'CrmFunnelStage', optional: true
  belongs_to :whatsapp_flow, optional: true
  belongs_to :target_inbox, class_name: 'Inbox', optional: true
  belongs_to :assignee, class_name: 'User', optional: true

  before_validation :normalize_attributes

  validates :name, presence: { message: ->(*) { I18n.t('crm_leads.errors.name_blank') } },
                   length: { maximum: 120, message: ->(*) { I18n.t('crm_leads.errors.name_too_long') } }
  validates :name, uniqueness: { scope: :account_id, case_sensitive: false,
                                 message: ->(*) { I18n.t('crm_leads.errors.name_taken') } }
  validates :condition_type, inclusion: { in: CONDITION_TYPES, message: ->(*) { I18n.t('crm_leads.errors.condition_invalid') } }
  validates :keyword, length: { maximum: 255, message: ->(*) { I18n.t('crm_leads.errors.keyword_too_long') } }
  validate :condition_complete
  validate :funnel_allowed
  validate :stage_allowed
  validate :target_inbox_allowed, if: -> { target_inbox_id.present? && will_save_change_to_target_inbox_id? }
  validate :assignee_allowed, if: -> { assignee_id.present? && (will_save_change_to_assignee_id? || will_save_change_to_funnel_id?) }

  scope :active, -> { where(active: true) }
  scope :ordered, -> { order(Arel.sql('lower(name)'), :id) }

  # Active rules for a lead received by the source: the ones of this source
  # first, then the "any source" ones, oldest first.
  def self.for_lead_source(source)
    rules = active.where(account_id: source.account_id, condition_type: 'lead_source')
    rules.where(lead_source_id: source.id).or(rules.where(any_lead_source: true)).order(:any_lead_source, :id)
  end

  # The record or text the condition depends on is gone (inbox, label or lead
  # source deleted): the rule matches nothing until someone edits it.
  def incomplete?
    return false if any_lead_source?

    field = CONDITION_FIELDS[condition_type]
    field.present? && self[field].blank?
  end

  # Where the card goes: the chosen stage or, when it was deleted, the first
  # open stage of the funnel.
  def target_stage
    stage || funnel&.first_open_stage
  end

  def keyword_in?(text)
    keyword.present? && text.to_s.downcase.include?(keyword.downcase)
  end

  private

  def normalize_attributes
    self.name = name.squish if name.present?
    self.keyword = keyword.squish.presence if keyword
    normalize_condition
    normalize_actions
  end

  def normalize_condition
    CONDITION_FIELDS.each { |type, field| self[field] = nil if type != condition_type }
    self.any_lead_source = false unless condition_type == 'lead_source'
    self.lead_source_id = nil if any_lead_source
  end

  def normalize_actions
    return if funnel_id.present?

    self.stage_id = nil
    self.assignee_id = nil
  end

  # A rule whose target was deleted can still be turned off or renamed.
  def condition_complete
    field = CONDITION_FIELDS[condition_type]
    return if field.nil? || condition_target_valid?
    return unless active || new_record? || condition_changed?

    errors.add(field, I18n.t("crm_leads.errors.#{condition_type}_required"))
  end

  def condition_target_valid?
    return keyword.present? if condition_type == 'first_message'
    return true if condition_type == 'lead_source' && any_lead_source

    target = { 'inbox' => inbox, 'label' => label, 'lead_source' => lead_source, 'whatsapp_flow' => whatsapp_flow }[condition_type]
    return false if target.is_a?(WhatsappFlow) && target.removed?

    target.present? && target.account_id == account_id
  end

  def condition_changed?
    changes_to_save.keys.intersect?(['condition_type', 'any_lead_source', *CONDITION_FIELDS.values.map(&:to_s)])
  end

  def funnel_allowed
    return if funnel_id.blank? || funnel&.account_id == account_id

    errors.add(:funnel_id, I18n.t('crm_leads.errors.funnel_not_found'))
  end

  def stage_allowed
    return if stage_id.blank? || stage&.funnel_id == funnel_id

    errors.add(:stage_id, I18n.t('crm_leads.errors.stage_not_in_funnel'))
  end

  # Same inboxes a lead source accepts: a conversation opens there without a
  # first message.
  def target_inbox_allowed
    if target_inbox.blank? || target_inbox.account_id != account_id
      errors.add(:target_inbox_id, I18n.t('crm_leads.errors.target_inbox_not_found'))
    elsif CrmLeadSource::CONVERSATION_CHANNELS.exclude?(target_inbox.channel_type)
      errors.add(:target_inbox_id, I18n.t('crm_leads.errors.target_inbox_not_supported'))
    end
  end

  def assignee_allowed
    return if funnel.present? && funnel.account_id == account_id && funnel.assignable_user?(assignee)

    errors.add(:assignee_id, I18n.t('crm_leads.errors.assignee_not_allowed'))
  end
end
