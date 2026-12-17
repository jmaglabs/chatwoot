# Checks the endpoint answer against the contract and turns it into a small, safe hash.
#
# The answer comes from another company's system, so everything is treated as plain text:
# sizes are cut, at most 20 fields are kept, unknown types become "text", unknown colors
# become "gray" and only https links survive. Nothing here is ever rendered as HTML.
class Integrations::ExternalContactLookup::ResponseParser
  MAX_FIELDS = 20
  FIELD_TYPES = %w[text number date link badge].freeze
  BADGE_COLORS = %w[green yellow red gray].freeze
  LIMITS = { name: 200, external_id: 100, label: 60, value: 500, url: 2048 }.freeze

  class ContractError < StandardError
    attr_reader :code, :details

    def initialize(code, details = {})
      @code = code
      @details = details
      super(code.to_s)
    end
  end

  Result = Data.define(:payload, :warnings)

  def self.parse(body)
    new(body).parse
  end

  def initialize(body)
    @body = body.to_s
    @warnings = []
  end

  def parse
    data = parse_json
    raise ContractError, :not_an_object unless data.is_a?(Hash)
    raise ContractError, :missing_found unless data.key?('found')
    raise ContractError, :found_not_boolean unless [true, false].include?(data['found'])

    payload = data['found'] ? found_payload(data) : { found: false }
    Result.new(payload: payload, warnings: @warnings)
  end

  private

  def parse_json
    JSON.parse(@body)
  rescue JSON::ParserError, EncodingError
    raise ContractError, :invalid_json
  end

  def found_payload(data)
    name = text(data['name'], LIMITS[:name])
    raise ContractError, :missing_name if name.blank?

    {
      found: true,
      name: name,
      external_id: text(data['external_id'], LIMITS[:external_id]).presence,
      profile_url: profile_url(data['profile_url']),
      fields: fields(data['fields'])
    }
  end

  def profile_url(value)
    return if value.nil?

    url = safe_url(value)
    @warnings << { code: :profile_url_ignored } if url.nil?
    url
  end

  def fields(value)
    return [] if value.nil?
    raise ContractError, :fields_not_a_list unless value.is_a?(Array)

    if value.size > MAX_FIELDS
      @warnings << { code: :too_many_fields, count: value.size, max: MAX_FIELDS }
      value = value.first(MAX_FIELDS)
    end

    value.each_with_index.filter_map { |item, index| field(item, index + 1) }
  end

  def field(item, position)
    unless item.is_a?(Hash)
      @warnings << { code: :field_ignored, position: position }
      return
    end

    label = text(item['label'], LIMITS[:label])
    value = text(item['value'], LIMITS[:value])
    if label.blank? || value.blank?
      @warnings << { code: :field_incomplete, position: position }
      return
    end

    build_field(label, value, item, position)
  end

  def build_field(label, value, item, position)
    type = field_type(item['type'], position)
    color = type == 'badge' ? badge_color(item['color'], position) : nil

    if type == 'link'
      url = safe_url(value)
      return { label: label, value: value, type: 'text' }.tap { @warnings << { code: :link_ignored, position: position } } if url.nil?

      value = url
    end

    { label: label, value: value, type: type, color: color }.compact
  end

  def field_type(value, position)
    type = value.to_s.downcase
    return type if FIELD_TYPES.include?(type)

    @warnings << { code: :unknown_type, position: position } if value.present?
    'text'
  end

  def badge_color(value, position)
    color = value.to_s.downcase
    return color if BADGE_COLORS.include?(color)

    @warnings << { code: :unknown_color, position: position } if value.present?
    'gray'
  end

  # Only strings, numbers and booleans are accepted; control characters are removed.
  def text(value, limit)
    string = case value
             when String then value
             when Numeric, TrueClass, FalseClass then value.to_s
             else return ''
             end
    string.scrub('').gsub(/[[:cntrl:]&&[^\n]]/, '').strip.truncate(limit, omission: '…')
  end

  def safe_url(value)
    url = text(value, LIMITS[:url])
    uri = URI.parse(url)
    uri.is_a?(URI::HTTPS) && uri.host.present? && uri.userinfo.blank? ? uri.to_s : nil
  rescue URI::InvalidURIError
    nil
  end
end
