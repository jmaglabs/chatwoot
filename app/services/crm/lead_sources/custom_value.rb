# Turns a value sent for a custom field of a lead source into the value saved
# in the contact custom attributes, following the field type. Returns nil when
# the value does not fit the type.
#
#   cast({ 'type' => 'number' }, '1.500,50') # => 1500.5
#   cast({ 'type' => 'date' }, '31/12/2026')  # => '2026-12-31'
#   cast({ 'type' => 'checkbox' }, 'sim')     # => true
module Crm::LeadSources::CustomValue
  TEXT_MAX = 500
  TRUE_VALUES = %w[true 1 sim s yes y on checked].freeze
  FALSE_VALUES = %w[false 0 nao não n no off].freeze
  BRAZILIAN_DATE = %r{\A(\d{1,2})/(\d{1,2})/(\d{4})\z}
  # "1.500" and "1.500.000": dots as thousand separators.
  THOUSANDS = /\A-?\d{1,3}(\.\d{3})+\z/
  CASTS = { 'number' => :number, 'date' => :date, 'checkbox' => :checkbox }.freeze

  module_function

  def cast(field, raw)
    raw = single_value(field, raw)
    return if raw.is_a?(Hash) || raw.is_a?(Array)
    return option(field, raw) if field['type'] == 'list'

    public_send(CASTS.fetch(field['type'], :text), raw)
  end

  # A checkbox sent twice (hidden "false" + checked "true") keeps the last one.
  def single_value(field, raw)
    field['type'] == 'checkbox' ? Array.wrap(raw).last : Array.wrap(raw).first
  end

  def text(raw)
    raw.to_s.squish.truncate(TEXT_MAX).presence
  end

  # "1500", "1500.5", "1.500", "1.500,50" and "1,5" are all read.
  def number(raw)
    return raw if raw.is_a?(Numeric)

    text = raw.to_s.strip.delete(' ')
    text = text.delete('.').tr(',', '.') if text.include?(',') || text.match?(THOUSANDS)
    return unless text.match?(/\A-?\d+(\.\d+)?\z/)

    value = BigDecimal(text)
    value.frac.zero? ? value.to_i : value.to_f
  end

  def date(raw)
    text = raw.to_s.strip
    match = text.match(BRAZILIAN_DATE)
    parsed = match ? Date.new(match[3].to_i, match[2].to_i, match[1].to_i) : Date.iso8601(text.first(10))
    parsed.iso8601
  rescue ArgumentError, TypeError # Date::Error is an ArgumentError
    nil
  end

  def option(field, raw)
    text = raw.to_s.squish
    Array.wrap(field['options']).find { |item| item.casecmp?(text) }
  end

  def checkbox(raw)
    return raw if [true, false].include?(raw)

    text = raw.to_s.strip.downcase
    return true if TRUE_VALUES.include?(text)

    false if FALSE_VALUES.include?(text)
  end
end
