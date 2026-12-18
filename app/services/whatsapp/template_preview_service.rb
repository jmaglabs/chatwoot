# Describes a template as the customer sees it: title, body, footer and buttons,
# with the variables filled the same way Whatsapp::TemplateProcessorService sends them.
# Only reads: it never changes the params nor what goes to Meta.
class Whatsapp::TemplatePreviewService
  PLACEHOLDER = /{{\s*([^}]+?)\s*}}/
  MEDIA_TYPES = %w[image video document].freeze
  BUTTON_TYPES = {
    'QUICK_REPLY' => 'quick_reply', 'URL' => 'url', 'PHONE_NUMBER' => 'phone', 'COPY_CODE' => 'copy_code', 'OTP' => 'copy_code',
    'FLOW' => 'flow', 'VOICE_CALL' => 'call', 'ORDER_DETAILS' => 'order'
  }.freeze
  # Authentication templates come back from Meta with the copy button as a link to this page.
  OTP_LINK = %r{\Ahttps://www\.whatsapp\.com/otp/}i

  def initialize(channel:, template_params:)
    @channel = channel
    @template_params = template_params.deep_dup
  end

  # nil when the inbox does not have the template (anymore).
  def perform
    return if template.blank?

    badge.merge('header' => header, 'body' => body, 'footer' => footer, 'buttons' => buttons).compact_blank
  end

  # What is known without the template itself.
  def badge
    { 'name' => @template_params['name'].to_s, 'language' => @template_params['language'] }.compact_blank
  end

  def self.http_url(url)
    url = url.to_s.strip.gsub(' ', '%20')
    url if url.match?(%r{\Ahttps?://[^\s]+\z}i) && !url.match?(PLACEHOLDER)
  end

  private

  def template
    return @template if defined?(@template)

    same_name = Array(@channel.message_templates).select do |item|
      item['name'] == @template_params['name'] && item['language'].to_s.casecmp?(@template_params['language'].to_s)
    end
    @template = same_name.find { |item| item['status'].to_s.casecmp?('approved') } || same_name.first
  end

  def params
    @params ||= Whatsapp::TemplateParameterConverterService.new(@template_params, nil).normalize_to_enhanced['processed_params'] || {}
  end

  def component(type)
    Array(template['components']).find { |item| item['type'].to_s.casecmp?(type) } || {}
  end

  def header
    format = component('HEADER')['format'].to_s.downcase
    return text_header if format == 'text'
    return location_header if format == 'location'

    media_header(format) if MEDIA_TYPES.include?(format)
  end

  def text_header
    text = fill(component('HEADER')['text'], params['header'])
    { 'type' => 'text', 'text' => text } if text.present?
  end

  def media_header(format)
    data = params['header'] || {}
    { 'type' => format, 'url' => self.class.http_url(data['media_url']), 'name' => data['media_name'].presence }.compact
  end

  def location_header
    data = params['header'] || {}
    data = data['location'] if data['location'].is_a?(Hash)
    { 'type' => 'location' }.merge(data.slice('latitude', 'longitude', 'name', 'address').compact_blank)
  end

  def body
    fill(component('BODY')['text'], params['body'])
  end

  def footer
    fill(component('FOOTER')['text'], params['footer'])
  end

  def buttons
    Array(component('BUTTONS')['buttons']).each_with_index.map do |button, index|
      value = Array(params['buttons'])[index].try(:[], 'parameter').to_s.strip
      build_button(button, value)
    end
  end

  def build_button(button, value)
    type = BUTTON_TYPES.fetch(button['type'].to_s.upcase, 'other')
    type = 'copy_code' if type == 'url' && button['url'].to_s.match?(OTP_LINK)
    { 'type' => type, 'text' => button['text'].to_s }.merge(button_target(type, button, value)).compact_blank
  end

  def button_target(type, button, value)
    case type
    when 'url' then { 'url' => self.class.http_url(value.present? ? button['url'].to_s.gsub(PLACEHOLDER) { value } : button['url']) }
    when 'copy_code' then { 'code' => value }
    when 'phone' then { 'phone' => button['phone_number'].to_s }
    else {}
    end
  end

  # A variable without a value stays as {{1}}, so the preview never invents text.
  def fill(text, values)
    text.to_s.gsub(PLACEHOLDER) do |placeholder|
      value = (values || {})[Regexp.last_match(1)]
      value.present? ? display_value(value) : placeholder
    end
  end

  def display_value(value)
    parameter = parameter_builder.build_parameter(value)
    return parameter[:text] if parameter[:type] == 'text'

    parameter.dig(parameter[:type].to_sym, :fallback_value).to_s
  end

  def parameter_builder
    @parameter_builder ||= Whatsapp::PopulateTemplateParametersService.new
  end
end
