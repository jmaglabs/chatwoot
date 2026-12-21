# Button and call-permission rules of Whatsapp::Templates::FormBuilder (JMAG Labs fork).
# Limits from Meta: up to 10 buttons, 2 links, 1 call and 1 copy code; the call permission request goes alone.
module Whatsapp::Templates::ButtonValidation
  include Whatsapp::Templates::MetaRules

  private

  def validate_buttons
    return if buttons.empty? || call_permission?

    add(:buttons, 'too_many_buttons', count: LIMITS[:buttons]) if buttons.size > LIMITS[:buttons]
    count_limits
    buttons.each_with_index { |button, index| validate_button(button, index) }
  end

  def count_limits
    types = buttons.map { |button| button['type'].to_s.upcase }
    add(:buttons, 'too_many_url', count: LIMITS[:url_buttons]) if types.count('URL') > LIMITS[:url_buttons]
    add(:buttons, 'too_many_phone', count: LIMITS[:phone_buttons]) if types.count('PHONE_NUMBER') > LIMITS[:phone_buttons]
    add(:buttons, 'too_many_copy_code', count: LIMITS[:copy_code_buttons]) if types.count('COPY_CODE') > LIMITS[:copy_code_buttons]
  end

  def validate_button(button, index)
    type = button['type'].to_s.upcase
    field = "buttons.#{index}"
    return add("#{field}.type", 'button_type') unless BUTTON_TYPES.include?(type)
    return validate_copy_code(button, field) if type == 'COPY_CODE'

    validate_button_text(button, field)
    validate_url_button(button, field) if type == 'URL'
    add("#{field}.phone_number", 'phone_format') if type == 'PHONE_NUMBER' && !button['phone_number'].to_s.strip.match?(PHONE_PATTERN)
  end

  def validate_button_text(button, field)
    text = button['text'].to_s.strip
    add("#{field}.text", 'required') if text.blank?
    add("#{field}.text", 'too_long', count: LIMITS[:button_text]) if text.length > LIMITS[:button_text]
  end

  def validate_copy_code(button, field)
    code = button['example'].to_s.strip
    add("#{field}.example", 'required') if code.blank?
    add("#{field}.example", 'too_long', count: LIMITS[:copy_code]) if code.length > LIMITS[:copy_code]
  end

  # One variable allowed, only at the end of the URL ("https://site.com/pedido/{{1}}").
  def validate_url_button(button, field)
    url = button['url'].to_s.strip
    return add("#{field}.url", 'url_format') unless url.match?(URL_PATTERN)
    return add("#{field}.url", 'too_long', count: LIMITS[:url]) if url.length > LIMITS[:url]

    names = variables(url)
    return if names.empty?
    return add("#{field}.url", 'url_variable') unless names == ['1'] && url.end_with?('{{1}}')

    add("#{field}.example", 'samples_required') if button['example'].to_s.strip.blank?
  end

  # The panel sends these templates with body variables only, and Meta's example has no buttons.
  def validate_call_permission
    return unless call_permission?

    add(:call_permission, 'call_permission_category') if category == 'AUTHENTICATION'
    header_has_variables = header_format == 'TEXT' && variables(header['text']).any?
    add('header.format', 'call_permission_header') if media_header? || header_has_variables
  end
end
