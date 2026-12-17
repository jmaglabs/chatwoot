# Reads what Chatwoot needs from a Flow JSON: the screens (to choose the first one
# when sending) and the field labels and option titles (to show the answers).
# Dynamic texts such as "${data.title}" are ignored.
class Whatsapp::Flows::FlowJsonParser
  OPTION_SOURCES = %w[data-source list-items].freeze
  MAX_FIELDS = 200

  def initialize(json)
    @json = json.is_a?(Hash) ? json : {}
    @labels = {}
    @options = {}
  end

  def perform
    Array(@json['screens']).each { |screen| walk(screen['layout']) if screen.is_a?(Hash) }
    { screens: screens, field_labels: @labels, field_options: @options }
  end

  private

  def screens
    Array(@json['screens']).filter_map do |screen|
      next unless screen.is_a?(Hash) && screen['id'].present?

      { 'id' => screen['id'].to_s, 'title' => static_text(screen['title']) }.compact
    end
  end

  def walk(node)
    case node
    when Array then node.each { |child| walk(child) }
    when Hash
      collect(node)
      node.each_value { |value| walk(value) if value.is_a?(Hash) || value.is_a?(Array) }
    end
  end

  def collect(node)
    name = node['name']
    return unless name.is_a?(String) && name.present? && @labels.size < MAX_FIELDS

    label = field_label(node)
    @labels[name] ||= label if label
    options = option_titles(node)
    @options[name] = options if options.present?
  end

  def field_label(node)
    static_text(node['label']) || static_text(node['text'])
  end

  def option_titles(node)
    items = OPTION_SOURCES.lazy.map { |key| node[key] }.find { |value| value.is_a?(Array) }
    Array(items).each_with_object({}) do |item, titles|
      next unless item.is_a?(Hash) && item['id'].present?

      title = static_text(item['title'])
      titles[item['id'].to_s] = title if title
    end
  end

  def static_text(value)
    return unless value.is_a?(String)

    text = value.strip
    text if text.present? && !text.start_with?('${')
  end
end
