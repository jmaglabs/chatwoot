# Each lead source ("Fonte de captação") gets its own list of form fields:
# the standard ones (name, e-mail, phone, card title, value, message) and the
# custom fields the account adds, each one on or off and required or optional.
#
# Additive only. Existing sources get the six current fields, all on and
# optional, with the names of the old "Mapeamento de campos" copied over, and
# keep the old rule (any of name, e-mail or phone is enough). New sources ask
# for a name and an e-mail or a phone (require_contact_identity).
# A refused delivery keeps the names of the missing or invalid fields.
# rubocop:disable Style/OneClassPerFile
class AddFieldsToCrmLeadSources < ActiveRecord::Migration[8.0]
  # Plain model, so later changes to the app model cannot break this file.
  class LeadSource < ApplicationRecord
    self.table_name = 'crm_lead_sources'
  end

  STANDARD_FIELDS = %w[name email phone title value notes].freeze

  def up
    add_column :crm_lead_sources, :form_fields, :jsonb, null: false, default: []
    add_column :crm_lead_sources, :require_contact_identity, :boolean, null: false, default: false
    change_column_default :crm_lead_sources, :require_contact_identity, from: false, to: true
    add_column :crm_lead_source_events, :error_fields, :string, array: true, null: false, default: []

    LeadSource.reset_column_information
    LeadSource.find_each do |source|
      source.update_columns(form_fields: legacy_fields(source.field_mapping)) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  def down
    remove_column :crm_lead_source_events, :error_fields
    remove_column :crm_lead_sources, :require_contact_identity
    remove_column :crm_lead_sources, :form_fields
  end

  private

  def legacy_fields(mapping)
    mapping = mapping.is_a?(Hash) ? mapping : {}
    STANDARD_FIELDS.map do |key|
      form_key = mapping[key].is_a?(String) ? mapping[key].strip : ''
      { 'key' => key, 'kind' => 'standard', 'enabled' => true, 'required' => false, 'form_key' => form_key }
    end
  end
end
# rubocop:enable Style/OneClassPerFile
