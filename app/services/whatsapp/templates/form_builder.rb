# Turns the "Novo modelo" form of Settings › WhatsApp templates into the body Meta expects (JMAG Labs fork).
#
# The form is validated here too (the screen checks the same rules first), so Meta only gets templates that follow
# its format. Variables are positional ({{1}}, {{2}}...), each with a sample, as Meta asks for review.
# https://developers.facebook.com/documentation/business-messaging/whatsapp/templates/components
# https://developers.facebook.com/documentation/business-messaging/whatsapp/templates/authentication-templates/authentication-templates
# https://developers.facebook.com/docs/whatsapp/cloud-api/calling/user-call-permissions
#
#   builder = Whatsapp::Templates::FormBuilder.new(form, header_handle: handle)
#   builder.errors   # => [{ field: 'body.text', message: '...' }]
#   builder.payload  # => { name:, language:, category:, components: [...] }
class Whatsapp::Templates::FormBuilder
  include Whatsapp::Templates::MetaRules
  include Whatsapp::Templates::TextValidation
  include Whatsapp::Templates::ButtonValidation

  attr_reader :errors

  # `editing` keeps the name and language of the template (Meta does not change them on edit).
  def initialize(form, header_handle: nil, editing: nil)
    @form = (form || {}).to_h.deep_stringify_keys
    @header_handle = header_handle
    @editing = editing
    @errors = []
    validate
  end

  def valid?
    errors.empty?
  end

  def name
    (@editing ? @editing['name'] : @form['name']).to_s.strip
  end

  def language
    (@editing ? @editing['language'] : @form['language']).to_s.strip
  end

  def category
    @form['category'].to_s.upcase
  end

  def authentication?
    category == 'AUTHENTICATION'
  end

  def media_header?
    MEDIA_FORMATS.include?(header_format)
  end

  def header_format
    format = header['format'].to_s.upcase
    format.presence || 'NONE'
  end

  def payload
    { name: name, language: language, category: category, components: components }
  end

  def components
    return authentication_components if authentication?

    [header_component, body_component, footer_component, buttons_component, call_permission_component].compact
  end

  private

  def header
    @form['header'].is_a?(Hash) ? @form['header'] : {}
  end

  def body
    @form['body'].is_a?(Hash) ? @form['body'] : {}
  end

  def footer
    @form['footer'].is_a?(Hash) ? @form['footer'] : {}
  end

  def buttons
    Array(@form['buttons']).select { |button| button.is_a?(Hash) }
  end

  def call_permission?
    ActiveModel::Type::Boolean.new.cast(@form['call_permission']) == true
  end

  def body_examples
    Array(body['examples']).map { |value| value.to_s.strip }
  end

  # --- Meta components -------------------------------------------------------

  def header_component
    case header_format
    when 'TEXT'
      component = { type: 'HEADER', format: 'TEXT', text: header['text'].to_s.strip }
      component[:example] = { header_text: [header['example'].to_s.strip] } if variables(header['text']).any?
      component
    when *MEDIA_FORMATS
      { type: 'HEADER', format: header_format, example: { header_handle: [@header_handle].compact } }
    end
  end

  def body_component
    text = body['text'].to_s.strip
    component = { type: 'BODY', text: text }
    component[:example] = { body_text: [body_examples] } if variables(text).any?
    component
  end

  def footer_component
    text = footer['text'].to_s.strip
    { type: 'FOOTER', text: text } if text.present?
  end

  # Quick replies first, then the other buttons: Meta refuses them mixed.
  def buttons_component
    return if buttons.empty? || call_permission?

    ordered = buttons.partition { |button| button['type'].to_s.upcase == 'QUICK_REPLY' }.flatten
    { type: 'BUTTONS', buttons: ordered.map { |button| meta_button(button) } }
  end

  def meta_button(button)
    text = button['text'].to_s.strip
    case button['type'].to_s.upcase
    when 'URL' then url_button(button, text)
    when 'PHONE_NUMBER' then { type: 'PHONE_NUMBER', text: text, phone_number: button['phone_number'].to_s.strip }
    when 'COPY_CODE' then { type: 'COPY_CODE', example: button['example'].to_s.strip }
    else { type: 'QUICK_REPLY', text: text }
    end
  end

  def url_button(button, text)
    url = button['url'].to_s.strip
    meta = { type: 'URL', text: text, url: url }
    meta[:example] = [button['example'].to_s.strip] if variables(url).any?
    meta
  end

  def call_permission_component
    { type: 'call_permission_request' } if call_permission?
  end

  # Meta writes the text of authentication templates; only these options are ours.
  def authentication_components
    footer_options = {}
    footer_options[:code_expiration_minutes] = code_expiration.to_i if code_expiration.present?
    [
      { type: 'BODY', add_security_recommendation: ActiveModel::Type::Boolean.new.cast(body['add_security_recommendation']) == true },
      ({ type: 'FOOTER', **footer_options } if footer_options.any?),
      { type: 'BUTTONS', buttons: [{ type: 'OTP', otp_type: 'COPY_CODE' }] }
    ].compact
  end

  def code_expiration
    footer['code_expiration_minutes'].to_s.strip.presence
  end

  # --- Validation ------------------------------------------------------------

  def validate
    validate_identity
    return if errors.any? { |error| error[:field] == 'category' }

    if authentication?
      validate_authentication
    else
      validate_header
      validate_body
      validate_footer
      validate_buttons
      validate_call_permission
    end
  end

  def validate_identity
    add(:category, 'category_invalid') unless CATEGORIES.include?(category)
    return if @editing

    validate_name
    add(:language, 'language_format') unless language.match?(LANGUAGE_PATTERN)
  end

  def validate_name
    return add(:name, 'name_required') if name.blank?

    add(:name, 'name_format') unless name.match?(NAME_PATTERN)
    add(:name, 'too_long', count: LIMITS[:name]) if name.length > LIMITS[:name]
  end

  def validate_authentication
    return if code_expiration.blank?
    return if code_expiration.match?(/\A\d+\z/) && CODE_EXPIRATION.cover?(code_expiration.to_i)

    add('footer.code_expiration_minutes', 'code_expiration', min: CODE_EXPIRATION.first, max: CODE_EXPIRATION.last)
  end

  def variables(text)
    text.to_s.scan(VARIABLE).flatten.map(&:strip)
  end

  def add(field, key, **)
    @errors << { field: field.to_s, message: I18n.t("whatsapp_templates.errors.#{key}", **) }
    nil
  end
end
