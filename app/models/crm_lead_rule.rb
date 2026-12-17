# == Schema Information
#
# Table name: crm_lead_rules
#
#  id             :bigint           not null, primary key
#  active         :boolean          default(FALSE), not null
#  condition_type :string(20)       not null
#  keyword        :string(255)
#  name           :string(120)      not null
#  created_at     :datetime         not null
#  updated_at     :datetime         not null
#  account_id     :bigint           not null
#  funnel_id      :bigint
#  inbox_id       :bigint
#  label_id       :bigint
#  lead_source_id :bigint
#  stage_id       :bigint
#  whatsapp_flow_id :bigint
#
# "Regra de lead": marks contacts as leads when its single condition happens.
#
#   whatsapp_ad    the customer wrote from a Click to WhatsApp ad
#   inbox          first message of the contact in the chosen inbox
#   label          the chosen label was added to the contact or conversation
#   lead_source    the contact came from the chosen lead source
#   first_message  the first message of the contact contains the text
#   whatsapp_flow  the contact answered the chosen WhatsApp Flow
#
# With a funnel, the rule also creates a card for each contact it marks.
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

  scope :active, -> { where(active: true) }
  scope :ordered, -> { order(Arel.sql('lower(name)'), :id) }

  # The record or text the condition depends on is gone (inbox, label or lead
  # source deleted): the rule matches nothing until someone edits it.
  def incomplete?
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
    CONDITION_FIELDS.each { |type, field| self[field] = nil if type != condition_type }
    self.stage_id = nil if funnel_id.blank?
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

    target = { 'inbox' => inbox, 'label' => label, 'lead_source' => lead_source, 'whatsapp_flow' => whatsapp_flow }[condition_type]
    target.present? && target.account_id == account_id
  end

  def condition_changed?
    changes_to_save.keys.intersect?(['condition_type', *CONDITION_FIELDS.values.map(&:to_s)])
  end

  def funnel_allowed
    return if funnel_id.blank? || funnel&.account_id == account_id

    errors.add(:funnel_id, I18n.t('crm_leads.errors.funnel_not_found'))
  end

  def stage_allowed
    return if stage_id.blank? || stage&.funnel_id == funnel_id

    errors.add(:stage_id, I18n.t('crm_leads.errors.stage_not_in_funnel'))
  end
end
