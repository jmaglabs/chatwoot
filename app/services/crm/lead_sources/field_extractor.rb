# Reads the lead fields (name, email, phone, title, value, notes) out of a
# payload received by a lead source, following the form names of the source
# and the common default keys ("nome", "e-mail", "telefone", "whatsapp", ...),
# and the custom fields of the source. A standard field turned off is not read,
# so its value goes to the other fields of the card.
class Crm::LeadSources::FieldExtractor
  # Keys that never become part of the card description.
  IGNORED_KEYS = %w[authenticity_token utf8 commit g-recaptcha-response h-captcha-response cf-turnstile-response
                    controller action format token].freeze
  MAX_EXTRA_FIELDS = 20
  MAX_FIELD_LENGTH = { 'name' => 255, 'email' => 255, 'phone' => 40, 'title' => 255, 'value' => 60, 'notes' => 5000 }.freeze

  attr_reader :used_keys

  # Params as a plain hash with string keys. Files sent in multipart forms are
  # ignored.
  def self.normalize_payload(params)
    hash = params.respond_to?(:to_unsafe_h) ? params.to_unsafe_h : params.to_h
    strip_uploads(hash.deep_stringify_keys)
  end

  def self.strip_uploads(value)
    case value
    when Hash then value.each_with_object({}) { |(key, item), memo| memo[key] = strip_uploads(item) unless upload?(item) }
    when Array then value.reject { |item| upload?(item) }.map { |item| strip_uploads(item) }
    else value
    end
  end

  def self.upload?(value)
    value.respond_to?(:original_filename) || value.respond_to?(:tempfile)
  end

  def initialize(source, payload)
    @source = source
    @payload = payload.is_a?(Hash) ? payload.deep_stringify_keys : {}
    @used_keys = Set.new
  end

  def perform
    CrmLeadSource::MAPPING_FIELDS.index_with { |field| extract(field) if @source.field_enabled?(field) }
  end

  # Values of the custom fields turned on, by key, with their type applied.
  # Fields that were sent with a value that does not fit go to `invalid`.
  #   { values: { 'empresa' => 'Acme' }, invalid: [field, ...] }
  def custom_fields
    @source.enabled_custom_fields.each_with_object({ values: {}, invalid: [] }) do |field, memo|
      raw = custom_raw(field)
      next if raw.nil?

      value = Crm::LeadSources::CustomValue.cast(field, raw)
      value.nil? ? memo[:invalid] << field : memo[:values][field['key']] = value
    end
  end

  # Other top-level fields with a plain value (UTMs, company, city...), for
  # the card description.
  def extra_fields
    @payload.each_with_object({}) do |(key, value), extras|
      next unless extra_field?(key, value)

      extras[key.to_s.truncate(60)] = value.to_s.squish.truncate(300)
      break extras if extras.size >= MAX_EXTRA_FIELDS
    end
  end

  private

  def extra_field?(key, value)
    return false if used_keys.include?(key.downcase) || IGNORED_KEYS.include?(key.downcase) || key.start_with?('_')

    (value.is_a?(String) || value.is_a?(Numeric)) && value.to_s.strip.present?
  end

  def extract(field)
    @source.paths_for(field).each do |path|
      value = lookup(path)
      next if value.blank?

      @used_keys << path.split('.').first.downcase
      return clean(value, field)
    end
    nil
  end

  # A literal key wins ("e-mail", "contact.email" sent flat); otherwise the
  # path walks nested hashes ("contact.email" -> {"contact" => {"email"}}).
  # Keys are compared without case.
  def lookup(path)
    literal = fetch_key(@payload, path)
    return literal if literal.present?

    path.split('.').reduce(@payload) do |node, segment|
      break nil unless node.is_a?(Hash)

      fetch_key(node, segment)
    end
  end

  def fetch_key(hash, key)
    return hash[key] if hash.key?(key)

    match = hash.keys.find { |candidate| candidate.to_s.casecmp?(key) }
    match.nil? ? nil : hash[match]
  end

  def custom_raw(field)
    [field['form_key'].presence, field['key']].compact.uniq.each do |path|
      value = lookup(path)
      next if value.nil? || (value.respond_to?(:empty?) && value.empty?) || (value.is_a?(String) && value.strip.empty?)

      @used_keys << path.split('.').first.downcase
      return value
    end
    nil
  end

  def clean(value, field)
    value = value.first if value.is_a?(Array)
    return nil unless value.is_a?(String) || value.is_a?(Numeric)

    text = field == 'notes' ? value.to_s.strip : value.to_s.squish
    text.truncate(MAX_FIELD_LENGTH.fetch(field)).presence
  end
end
