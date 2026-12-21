# == Schema Information
#
# Table name: crm_lead_sources
#
#  id                       :bigint           not null, primary key
#  active                   :boolean          default(FALSE), not null
#  field_mapping            :jsonb            not null
#  form_fields              :jsonb            not null
#  labels                   :string           default([]), not null, is an Array
#  last_received_at         :datetime
#  name                     :string(120)      not null
#  received_count           :integer          default(0), not null
#  require_contact_identity :boolean          default(TRUE), not null
#  token                    :string           not null
#  created_at               :datetime         not null
#  updated_at               :datetime         not null
#  account_id               :bigint           not null
#  converted_rule_id        :bigint
#  default_assignee_id      :bigint
#  funnel_id                :bigint
#  inbox_id                 :bigint
#  stage_id                 :bigint
#
# Indexes
#
#  index_crm_lead_sources_on_account_id_and_lower_name  (account_id, lower((name)::text)) UNIQUE
#  index_crm_lead_sources_on_converted_rule_id          (converted_rule_id)
#  index_crm_lead_sources_on_funnel_id                  (funnel_id)
#  index_crm_lead_sources_on_inbox_id                   (inbox_id)
#  index_crm_lead_sources_on_stage_id                   (stage_id)
#  index_crm_lead_sources_on_token                      (token) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (converted_rule_id => crm_lead_rules.id) ON DELETE => nullify
#  fk_rails_...  (default_assignee_id => users.id) ON DELETE => nullify
#  fk_rails_...  (funnel_id => crm_funnels.id) ON DELETE => nullify
#  fk_rails_...  (inbox_id => inboxes.id) ON DELETE => nullify
#  fk_rails_...  (stage_id => crm_funnel_stages.id) ON DELETE => nullify
#
# require_contact_identity: the lead needs a name and an e-mail or a phone. Off
# only on sources created before the form fields, which accept any of the three;
# once on (always on new sources) it cannot be turned off.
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
  validate :form_fields_allowed, if: :will_save_change_to_form_fields?

  before_validation :normalize_attributes

  after_save :create_custom_attribute_definitions, if: :saved_change_to_form_fields?

  scope :ordered, -> { order(Arel.sql('lower(name)'), :id) }

  def public_url
    "#{ENV.fetch('FRONTEND_URL', '').to_s.chomp('/')}/crm/leads/#{token}"
  end

  # Names read by the intake: the form name first, then the default keys.
  def paths_for(field)
    mapped = form_field(field)&.dig('form_key').presence
    mapped ||= field_mapping[field].presence if field_mapping.is_a?(Hash)
    [mapped, *DEFAULT_KEYS.fetch(field, [])].compact.uniq
  end

  def fields_list
    form_fields.presence || Crm::LeadSources::FieldConfig.defaults
  end

  def form_field(key)
    fields_list.find { |field| field['key'] == key && !Crm::LeadSources::FieldConfig.custom?(field) }
  end

  def field_enabled?(key)
    form_field(key).nil? || form_field(key)['enabled'] == true
  end

  def enabled_custom_fields
    fields_list.select { |field| Crm::LeadSources::FieldConfig.custom?(field) && field['enabled'] }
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
    self.require_contact_identity = true if new_record? || require_contact_identity_in_database
    normalize_form_fields
  end

  # An old API client may still send only field_mapping: its names go to the
  # standard fields. Otherwise field_mapping follows form_fields.
  def normalize_form_fields
    return unless form_fields.nil? || form_fields.is_a?(Array)

    mapping_only = mapping_only_update?
    list = fields_to_normalize(mapping_only)
    return unless list.all? { |item| item.respond_to?(:to_h) }

    self.form_fields = Crm::LeadSources::FieldConfig.new(list).normalize
    self.field_mapping = mapping_from_fields unless mapping_only
  end

  def fields_to_normalize(mapping_only)
    list = form_fields.presence || Crm::LeadSources::FieldConfig.defaults
    mapping_only ? apply_mapping(list) : list
  end

  def mapping_only_update?
    will_save_change_to_field_mapping? && !will_save_change_to_form_fields? && field_mapping.is_a?(Hash)
  end

  def apply_mapping(list)
    list.map do |field|
      field = field.to_h.stringify_keys
      next field if Crm::LeadSources::FieldConfig.custom?(field) || MAPPING_FIELDS.exclude?(field['key'])

      field.merge('form_key' => field_mapping[field['key']].to_s)
    end
  end

  def mapping_from_fields
    form_fields.each_with_object({}) do |field, mapping|
      next if Crm::LeadSources::FieldConfig.custom?(field) || field['form_key'].blank?
      next unless field['form_key'].match?(MAPPING_PATH)

      mapping[field['key']] = field['form_key']
    end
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

  def form_fields_allowed
    problems = Crm::LeadSources::FieldConfig.new(form_fields).errors
    problems.concat(custom_attribute_conflicts) if problems.empty?
    problems.each { |key, values| errors.add(:form_fields, I18n.t("crm_lead_sources.errors.#{key}", **values)) }
  end

  # A custom field saved in a contact attribute that already exists must have
  # the same type.
  def custom_attribute_conflicts
    custom = fields_list.select { |field| Crm::LeadSources::FieldConfig.custom?(field) }
    return [] if custom.empty?

    types = contact_attribute_definitions(custom.pluck('key')).to_h { |item| [item.attribute_key, item.attribute_display_type] }
    custom.filter_map do |field|
      type = types[field['key']]
      [:field_type_conflict, { field: field['label'] }] if type && type != field['type']
    end
  end

  def contact_attribute_definitions(keys)
    CustomAttributeDefinition.where(account_id: account_id, attribute_model: :contact_attribute, attribute_key: keys)
  end

  # Custom fields show up on the contact like any other contact attribute.
  def create_custom_attribute_definitions
    custom = fields_list.select { |field| Crm::LeadSources::FieldConfig.custom?(field) }
    existing = contact_attribute_definitions(custom.pluck('key')).pluck(:attribute_key)
    custom.reject { |field| existing.include?(field['key']) }.each do |field|
      CustomAttributeDefinition.create!(
        account_id: account_id, attribute_model: :contact_attribute, attribute_key: field['key'],
        attribute_display_name: field['label'], attribute_display_type: field['type'],
        attribute_values: field['type'] == 'list' ? field['options'] : []
      )
    end
  end
end
