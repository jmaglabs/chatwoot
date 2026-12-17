# Form fields of a lead source ("Campos do formulário"), stored in
# crm_lead_sources.form_fields as a list of hashes:
#
#   key       name, email, phone, title, value, notes, or the key of a custom
#             field ("empresa"), saved in the contact custom attributes
#   kind      "standard" or "custom"
#   label     custom fields only: shown on the card and on the contact
#   type      custom fields only: text, number, date, list or checkbox
#   options   list fields only
#   enabled   name, e-mail and phone are always on
#   required  the public address refuses a lead without it
#   form_key  name of the field in the form or JSON; blank uses the default
#             names (nome, email, telefone...) or the custom key
#
#   config = Crm::LeadSources::FieldConfig.new(source.form_fields)
#   config.normalize # => list with the six standard fields, cleaned up
#   config.errors    # => [[:field_label_blank, { field: '...' }], ...]
class Crm::LeadSources::FieldConfig
  STANDARD_FIELDS = %w[name email phone title value notes].freeze
  FIXED_FIELDS = %w[name email phone].freeze
  # Name used in the examples and error messages when a standard field has no
  # form name (all of them are in CrmLeadSource::DEFAULT_KEYS).
  DEFAULT_FORM_NAMES = {
    'name' => 'nome', 'email' => 'email', 'phone' => 'telefone', 'title' => 'titulo', 'value' => 'valor',
    'notes' => 'mensagem'
  }.freeze
  CUSTOM_TYPES = %w[text number date list checkbox].freeze
  MAX_CUSTOM_FIELDS = 20
  MAX_OPTIONS = 50
  KEY_FORMAT = /\A[a-z][a-z0-9_]{0,39}\z/
  FORM_KEY_FORMAT = /\A[^.\s][^\s]{0,99}\z/
  LABEL_MAX = 60
  OPTION_MAX = 100

  def self.defaults
    new([]).normalize
  end

  def self.form_name(field)
    field['form_key'].presence || DEFAULT_FORM_NAMES[field['key']] || field['key']
  end

  def self.custom?(field)
    field['kind'] == 'custom'
  end

  def initialize(list)
    @list = list
  end

  # Standard fields first (missing ones are added, on and optional), then the
  # custom fields, each group in the order given.
  def normalize
    entries = Array.wrap(@list).filter_map { |item| normalize_entry(item) }
    custom, standard = entries.partition { |field| self.class.custom?(field) }
    standard = standard.uniq { |field| field['key'] }
    missing = STANDARD_FIELDS - standard.pluck('key')
    standard + missing.map { |key| standard_entry('key' => key, 'enabled' => true) } + custom
  end

  # Error keys of crm_lead_sources.errors, with their interpolations.
  def errors
    return [[:fields_invalid, {}]] unless @list.is_a?(Array) && @list.all? { |item| item.respond_to?(:to_h) }

    fields = normalize
    custom = fields.select { |field| self.class.custom?(field) }
    return [[:too_many_fields, { max: MAX_CUSTOM_FIELDS }]] if custom.size > MAX_CUSTOM_FIELDS

    custom.flat_map { |field| custom_errors(field) } + key_errors(custom) + form_key_errors(fields)
  end

  private

  def normalize_entry(item)
    return unless item.respond_to?(:to_h)

    item = item.to_h.stringify_keys
    key = item['key'].to_s.strip.downcase
    if item['kind'].to_s != 'custom' && STANDARD_FIELDS.include?(key)
      standard_entry(item.merge('key' => key))
    elsif item['kind'].to_s == 'custom'
      custom_entry(item.merge('key' => key))
    end
  end

  def standard_entry(item)
    enabled = FIXED_FIELDS.include?(item['key']) || boolean(item['enabled'])
    { 'key' => item['key'], 'kind' => 'standard', 'enabled' => enabled, 'required' => enabled && boolean(item['required']),
      'form_key' => item['form_key'].to_s.strip }
  end

  def custom_entry(item)
    type = item['type'].to_s
    enabled = boolean(item['enabled'])
    {
      'key' => item['key'], 'kind' => 'custom', 'label' => item['label'].to_s.squish, 'type' => type,
      'options' => type == 'list' ? options(item['options']) : [],
      'enabled' => enabled, 'required' => enabled && boolean(item['required']), 'form_key' => item['form_key'].to_s.strip
    }
  end

  def options(values)
    Array.wrap(values).map { |value| value.to_s.squish }.compact_blank.uniq
  end

  def boolean(value)
    ActiveModel::Type::Boolean.new.cast(value) == true
  end

  def custom_errors(field)
    name = { field: field['label'].presence || field['key'] }
    errors = []
    errors << [:field_label_blank, {}] if field['label'].blank?
    errors << [:field_label_too_long, name.merge(max: LABEL_MAX)] if field['label'].length > LABEL_MAX
    errors << [:field_key_invalid, name] unless field['key'].match?(KEY_FORMAT)
    errors << [:field_type_invalid, name] unless CUSTOM_TYPES.include?(field['type'])
    errors.concat(option_errors(field, name)) if field['type'] == 'list'
    errors
  end

  def option_errors(field, name)
    return [[:field_options_blank, name]] if field['options'].empty?
    return [[:field_options_too_many, name.merge(max: MAX_OPTIONS)]] if field['options'].size > MAX_OPTIONS
    return [[:field_option_too_long, name.merge(max: OPTION_MAX)]] if field['options'].any? { |option| option.length > OPTION_MAX }

    []
  end

  # Custom keys cannot repeat nor take the name of a contact attribute.
  def key_errors(custom)
    reserved = STANDARD_FIELDS + CustomAttributeDefinition::STANDARD_ATTRIBUTES[:contact] +
               CustomAttributeDefinition::AUTOMATION_ATTRIBUTES
    seen = Set.new
    custom.filter_map do |field|
      taken = reserved.include?(field['key']) || seen.include?(field['key'])
      seen << field['key']
      [:field_key_taken, { field: field['label'].presence || field['key'] }] if taken && field['key'].present?
    end
  end

  # Two fields cannot read the same form name.
  def form_key_errors(fields)
    seen = Set.new
    fields.select { |field| field['enabled'] }.filter_map do |field|
      label = field['label'].presence || field['key']
      next [:field_form_key_invalid, { field: label }] if field['form_key'].present? && !field['form_key'].match?(FORM_KEY_FORMAT)

      form_name = self.class.form_name(field).downcase
      taken = seen.include?(form_name)
      seen << form_name
      [:field_form_key_taken, { field: label, name: self.class.form_name(field) }] if taken
    end
  end
end
