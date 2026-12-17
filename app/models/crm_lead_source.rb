# == Schema Information
#
# Table name: crm_lead_sources
#
#  id                  :bigint           not null, primary key
#  active              :boolean          default(FALSE), not null
#  field_mapping       :jsonb            not null
#  labels              :string           default([]), not null, is an Array
#  last_received_at    :datetime
#  name                :string(120)      not null
#  received_count      :integer          default(0), not null
#  token               :string           not null
#  created_at          :datetime         not null
#  updated_at          :datetime         not null
#  account_id          :bigint           not null
#  converted_rule_id   :bigint
#  default_assignee_id :bigint
#  funnel_id           :bigint
#  inbox_id            :bigint
#  stage_id            :bigint
#
# A public address ("fonte de captação") that receives leads from websites,
# forms and other systems: it finds or creates the contact, applies the labels
# and marks it as a lead. Funnel, stage, inbox and assignee are set in the lead
# rules ("Lead chegou pela fonte de captação"); without a rule no card is made.
#
# funnel_id, stage_id, inbox_id and default_assignee_id are kept only as a
# record of the old settings: they were copied to the rule in converted_rule.
class CrmLeadSource < ApplicationRecord
  TOKEN_LENGTH = 36
  MAPPING_FIELDS = %w[name email phone title value notes].freeze
  # Keys tried, in order, when a field has no mapping (or the mapped key is empty).
  DEFAULT_KEYS = {
    'name' => %w[name nome full_name fullname nome_completo contact.name lead.name],
    'email' => %w[email e-mail e_mail mail contact.email lead.email],
    'phone' => %w[phone telefone whatsapp celular phone_number tel fone contact.phone contact.phone_number lead.phone],
    'title' => %w[title titulo título assunto subject],
    'value' => %w[value valor amount],
    'notes' => %w[message mensagem notes observacoes observações comments comentario comentário descricao descrição]
  }.freeze
  MAPPING_PATH = /\A[^.\s][^\s]{0,99}\z/
  MAX_LABELS = 20
  # Channels where a conversation can be opened without a first message.
  CONVERSATION_CHANNELS = %w[
    Channel::Api Channel::WebWidget Channel::Email Channel::Whatsapp Channel::Sms Channel::TwilioSms
  ].freeze

  belongs_to :account
  belongs_to :converted_rule, class_name: 'CrmLeadRule', optional: true
  has_many :events, -> { order(created_at: :desc, id: :desc) }, class_name: 'CrmLeadSourceEvent',
                                                                foreign_key: :lead_source_id, dependent: :delete_all,
                                                                inverse_of: :lead_source

  has_secure_token :token, length: TOKEN_LENGTH

  validates :name, presence: { message: ->(*) { I18n.t('crm_lead_sources.errors.name_blank') } },
                   length: { maximum: 120, message: ->(*) { I18n.t('crm_lead_sources.errors.name_too_long') } }
  validates :name, uniqueness: { scope: :account_id, case_sensitive: false,
                                 message: ->(*) { I18n.t('crm_lead_sources.errors.name_taken') } }
  validate :labels_allowed, if: :will_save_change_to_labels?
  validate :field_mapping_allowed, if: :will_save_change_to_field_mapping?

  before_validation :normalize_attributes

  scope :ordered, -> { order(Arel.sql('lower(name)'), :id) }

  def public_url
    "#{ENV.fetch('FRONTEND_URL', '').to_s.chomp('/')}/crm/leads/#{token}"
  end

  # Mapping used by the intake: explicit paths first, then the default keys.
  def paths_for(field)
    mapped = field_mapping.is_a?(Hash) ? field_mapping[field].presence : nil
    [mapped, *DEFAULT_KEYS.fetch(field, [])].compact.uniq
  end

  # Active rules that act on the leads of this source.
  def rules
    CrmLeadRule.for_lead_source(self)
  end

  # Rules of this source and the "any source" ones, on or off (shown on the
  # source page).
  def linked_rules
    rules = CrmLeadRule.where(account_id: account_id, condition_type: 'lead_source')
    rules.where(lead_source_id: id).or(rules.where(any_lead_source: true)).includes(:funnel).order(:any_lead_source, :id)
  end

  def regenerate_token!
    regenerate_token
  end

  private

  def normalize_attributes
    self.name = name.squish if name.present?
    self.labels = Array(labels).map { |label| label.to_s.strip.downcase }.compact_blank.uniq
    self.field_mapping = normalized_mapping
  end

  def normalized_mapping
    return {} if field_mapping.blank?
    return field_mapping unless field_mapping.is_a?(Hash)

    field_mapping.to_h.transform_keys(&:to_s).transform_values { |value| value.is_a?(String) ? value.strip : value }.compact_blank
  end

  def labels_allowed
    return errors.add(:labels, I18n.t('crm_lead_sources.errors.too_many_labels')) if labels.size > MAX_LABELS

    known = Label.where(account_id: account_id).pluck(:title).map(&:downcase)
    return if (labels - known).empty?

    errors.add(:labels, I18n.t('crm_lead_sources.errors.label_not_found'))
  end

  def field_mapping_allowed
    valid = field_mapping.is_a?(Hash) && field_mapping.all? do |field, path|
      MAPPING_FIELDS.include?(field) && path.is_a?(String) && path.match?(MAPPING_PATH)
    end
    errors.add(:field_mapping, I18n.t('crm_lead_sources.errors.field_mapping_invalid')) unless valid
  end
end
