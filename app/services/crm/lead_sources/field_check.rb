# Checks the fields of a lead against its source: returns the error code and
# the form names of the fields to fix, or nil when the lead can be received.
#
# - Sources from before the form fields (require_contact_identity off) keep
#   the old rule: any of name, e-mail or phone.
# - Other sources need a name and an e-mail or a phone.
# - Every required field turned on needs a value (a required checkbox must be
#   checked), and custom values must fit their type.
# The test lead ("Enviar lead de teste") is checked only for name and contact.
#
#   Crm::LeadSources::FieldCheck.new(source, fields, custom).problem
#   # => ['missing_required_fields', ['nome', 'email ou telefone']]
class Crm::LeadSources::FieldCheck
  def self.message(account, error_code, error_fields)
    key = "crm_lead_sources.errors.intake.#{error_code}"
    I18n.t(key, fields: error_fields.join(', '), locale: locale_for(account, key))
  end

  def self.locale_for(account, key)
    locale = account.locale.presence
    locale && I18n.exists?(key, locale) ? locale : :en
  end

  def initialize(source, fields, custom, test: false)
    @source = source
    @fields = fields
    @custom = custom
    @test = test
  end

  def problem
    return ['missing_contact_data', []] if !@source.require_contact_identity && @fields.values_at(:name, :email, :phone).all?(&:blank?)

    missing = missing_fields
    return ['missing_required_fields', missing] if missing.any?
    return ['invalid_fields', @custom[:invalid].map { |field| form_name(field) }] if @custom[:invalid].any?

    nil
  end

  private

  def missing_fields
    return contact_missing if @test

    (contact_missing + required_missing).uniq
  end

  def contact_missing
    return [] unless @source.require_contact_identity

    missing = []
    missing << form_name(@source.form_field('name')) if @fields[:name].blank?
    missing << contact_names if @fields[:email].blank? && @fields[:phone].blank?
    missing
  end

  def required_missing
    required = @source.fields_list.select { |field| field['enabled'] && field['required'] && field_missing?(field) }
    required.map { |field| form_name(field) }
  end

  def field_missing?(field)
    return @fields[field['key'].to_sym].blank? unless Crm::LeadSources::FieldConfig.custom?(field)
    return @custom[:values][field['key']] != true if field['type'] == 'checkbox'

    !@custom[:values].key?(field['key'])
  end

  def form_name(field)
    Crm::LeadSources::FieldConfig.form_name(field)
  end

  def contact_names
    names = %w[email phone].map { |key| form_name(@source.form_field(key)) }
    key = 'crm_lead_sources.intake.either'
    I18n.t(key, first: names.first, second: names.second, locale: self.class.locale_for(@source.account, key))
  end
end
