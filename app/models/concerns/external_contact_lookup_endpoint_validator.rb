# Settings of the "External contact lookup" integration (Integrations::Hook with
# app_id 'external_contact_lookup').
#
# - The token is only kept when Active Record Encryption is configured; without the keys
#   the integration cannot be saved, so the token is never stored as plain text.
# - The endpoint URL must follow Integrations::ExternalContactLookup::EndpointPolicy.
class ExternalContactLookupEndpointValidator < ActiveModel::Validator
  def validate(record)
    record.errors.add(:base, I18n.t('errors.external_contact_lookup.encryption_unavailable')) unless Integrations::ExternalContactLookup.available?

    validate_system_name(record)
    validate_endpoint_url(record)
  end

  private

  def validate_system_name(record)
    name = setting(record, 'system_name').to_s.strip
    return if name.present? && name.length <= 60

    record.errors.add(:base, I18n.t('errors.external_contact_lookup.invalid_system_name'))
  end

  def validate_endpoint_url(record)
    violation = Integrations::ExternalContactLookup::EndpointPolicy.violation(setting(record, 'endpoint_url'))
    return if violation.nil?

    record.errors.add(:base, I18n.t("errors.external_contact_lookup.endpoint.#{violation}"))
  end

  def setting(record, key)
    record.settings&.dig(key) || record.settings&.dig(key.to_sym)
  end
end
