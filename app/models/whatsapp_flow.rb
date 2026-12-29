# == Schema Information
#
# Table name: whatsapp_flows
#
#  id                :bigint           not null, primary key
#  categories        :jsonb            not null
#  contact_mapping   :jsonb            not null
#  field_labels      :jsonb            not null
#  field_options     :jsonb            not null
#  flow_json         :text
#  flow_json_pending :boolean          default(FALSE), not null
#  json_version      :string
#  name              :string           not null
#  removed_at        :datetime
#  screens           :jsonb            not null
#  status            :string           default("DRAFT"), not null
#  synced_at         :datetime
#  validation_errors :jsonb            not null
#  created_at        :datetime         not null
#  updated_at        :datetime         not null
#  account_id        :bigint           not null
#  flow_id           :string           not null
#  inbox_id          :bigint           not null
#
# Indexes
#
#  index_whatsapp_flows_on_account_id            (account_id)
#  index_whatsapp_flows_on_inbox_id              (inbox_id)
#  index_whatsapp_flows_on_inbox_id_and_flow_id  (inbox_id,flow_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (inbox_id => inboxes.id) ON DELETE => cascade
#
# A WhatsApp Flow of a WhatsApp Cloud API inbox, copied from the Meta Flows API
# (GET /<WABA_ID>/flows). Chatwoot creates, edits, publishes and
# sends them, and reads the answers (nfm_reply).
#
#   screens         [{ "id" => "WELCOME", "title" => "Boas-vindas" }], from the Flow JSON
#   field_labels    { "field_name" => "Label shown in the Flow" }, from the Flow JSON
#   field_options   { "field_name" => { "option_id" => "Option title" } }, from the Flow JSON
#   contact_mapping { "field_name" => "name" | "email" | "phone" | "custom_attribute:<key>" }
#   flow_json       Flow JSON last saved or read through Chatwoot (phone preview of the Flow screen)
#   flow_json_pending true while Meta has not accepted that copy yet (publishing waits)
#   removed_at      set when an administrator deleted here a Flow that Meta does not delete
#                   (Whatsapp::Flows::RemoveService); only late answers still use the record
class WhatsappFlow < ApplicationRecord
  logs_activity name: :name, only: %i[name flow_json contact_mapping], gone: :removed_at, pause: 1.hour

  STATUSES = %w[DRAFT PUBLISHED DEPRECATED BLOCKED THROTTLED].freeze
  SENDABLE_STATUSES = %w[PUBLISHED THROTTLED].freeze
  DEPRECATABLE_STATUSES = %w[PUBLISHED THROTTLED BLOCKED].freeze
  CATEGORIES = %w[SIGN_UP SIGN_IN APPOINTMENT_BOOKING LEAD_GENERATION CONTACT_US CUSTOMER_SUPPORT SURVEY OTHER].freeze
  MAX_NAME_LENGTH = 200
  CONTACT_TARGETS = %w[name email phone].freeze
  CUSTOM_ATTRIBUTE_PREFIX = 'custom_attribute:'.freeze
  TOKEN_PREFIX = 'cwflow'.freeze

  belongs_to :account
  belongs_to :inbox
  has_many :lead_rules, class_name: 'CrmLeadRule', dependent: :nullify

  validates :flow_id, presence: true, uniqueness: { scope: :inbox_id }
  validates :name, presence: true
  validates :status, inclusion: { in: STATUSES }
  validate :contact_mapping_allowed

  scope :visible, -> { where(removed_at: nil) }
  scope :removed, -> { where.not(removed_at: nil) }
  scope :sendable, -> { visible.where(status: SENDABLE_STATUSES) }
  scope :ordered, -> { order(Arel.sql('lower(name)'), :id) }

  # Sent with the message and returned by Meta in the answer, so the answer can be
  # tied to this Flow even when it does not quote the original message.
  def self.build_token(meta_flow_id)
    "#{TOKEN_PREFIX}.#{meta_flow_id}.#{SecureRandom.hex(6)}"
  end

  def self.meta_flow_id_from_token(token)
    prefix, meta_flow_id, = token.to_s.split('.', 3)
    meta_flow_id if prefix == TOKEN_PREFIX && meta_flow_id.present?
  end

  # What "Apagar" does on Meta for a status; the confirmation shown to the
  # administrator depends on it.
  def self.removal_effect(status)
    return :delete if status == 'DRAFT'

    DEPRECATABLE_STATUSES.include?(status) ? :deprecate : :none
  end

  def removed?
    removed_at.present?
  end

  def sendable?
    !removed? && SENDABLE_STATUSES.include?(status)
  end

  def draft?
    status == 'DRAFT'
  end

  def pages_pending?
    flow_json_pending && flow_json.present?
  end

  def deprecatable?
    DEPRECATABLE_STATUSES.include?(status)
  end

  # Fields read from the Flow JSON, the only ones the contact mapping can use.
  def field_keys
    ((field_labels.is_a?(Hash) ? field_labels.keys : []) + (field_options.is_a?(Hash) ? field_options.keys : [])).uniq
  end

  def screen_ids
    Array(screens).filter_map { |screen| screen['id'] }
  end

  def label_for(field)
    field_labels[field.to_s].presence if field_labels.is_a?(Hash)
  end

  def option_title(field, option_id)
    field_options.dig(field.to_s, option_id.to_s).presence if field_options.is_a?(Hash)
  end

  def push_payload
    {
      id: id,
      inbox_id: inbox_id,
      flow_id: flow_id,
      name: name,
      status: status,
      categories: categories,
      json_version: json_version,
      validation_errors: validation_errors,
      screens: screens,
      field_labels: field_labels,
      field_options: field_options,
      contact_mapping: contact_mapping,
      synced_at: synced_at&.to_i,
      has_local_pages: flow_json.present?,
      pages_pending: flow_json_pending
    }
  end

  # Payload of the administrator screens: the lead rules are shown before a
  # Flow is deleted (they are turned off). Preload :lead_rules for lists.
  def admin_payload
    push_payload.merge(lead_rules: lead_rules.sort_by(&:id).map { |rule| { id: rule.id, name: rule.name, active: rule.active } })
  end

  private

  def contact_mapping_allowed
    return errors.add(:contact_mapping, :invalid) unless contact_mapping.is_a?(Hash)

    contact_mapping.each_value do |target|
      next if allowed_target?(target.to_s)

      errors.add(:contact_mapping, I18n.t('whatsapp_flows.errors.mapping_invalid', target: target))
    end
  end

  def allowed_target?(target)
    return true if CONTACT_TARGETS.include?(target)
    return false unless target.start_with?(CUSTOM_ATTRIBUTE_PREFIX)

    contact_attribute_keys.include?(target.delete_prefix(CUSTOM_ATTRIBUTE_PREFIX))
  end

  def contact_attribute_keys
    @contact_attribute_keys ||= CustomAttributeDefinition.where(account_id: account_id, attribute_model: :contact_attribute).pluck(:attribute_key)
  end
end
