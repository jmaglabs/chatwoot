# The OpenAPI document published at /api-reference: swagger/swagger.json (built by `rails swagger:build`),
# with only the routes this installation has, the texts in Portuguese, its name and its address.
class ApiReference::Document
  SWAGGER_DIR = Rails.root.join('swagger')
  METHODS = %w[get post put patch delete].freeze
  # The product name in a sentence, not in a header name, an address or a class name.
  PRODUCT_NAME = %r{(?<![\w./@-])Chatwoot(?![\w-]|\.\w)}
  PRODUCT_SITE = /\bchatwoot\.(?:com|help)\b/
  PRODUCT_URL = %r{https://(?:app|www)\.chatwoot\.com}

  class << self
    # The same JSON serves every request until a file, the name, the address or the systems of the installation change.
    def json(brand:, base_url:)
      key = [brand, base_url, source_files.map(&:mtime), AccountSystems.available]
      return @json if @json_key == key

      json = new(brand: brand, base_url: base_url).as_json.to_json
      @json_key = key
      @json = json
    end

    private

    def source_files
      [SWAGGER_DIR.join('swagger.json'), SWAGGER_DIR.join('translations/pt_BR.yml'), *SWAGGER_DIR.glob('guides/*.md')]
    end
  end

  def initialize(brand:, base_url:)
    @brand = brand.presence || 'API'
    @base_url = base_url.to_s.chomp('/')
  end

  def as_json(*)
    document = JSON.parse(SWAGGER_DIR.join('swagger.json').read)
    document['paths'] = published_paths(document['paths'])
    document['tags'] = used_tags(document)
    document['x-tagGroups'] = menu(document)
    document.delete('x-menu')
    localized = localize(document)
    localized.merge(
      'info' => { 'title' => "API #{@brand}", 'version' => Chatwoot.config[:version], 'description' => guides.first&.fetch(:body),
                  'license' => document.dig('info', 'license') },
      'servers' => [{ 'url' => @base_url }],
      'x-guides' => guides
    )
  end

  private

  # A documented route that does not exist here (a feature this installation does not have) is left out.
  def published_paths(paths)
    routes = ApiReference::Routes.signatures
    paths.filter_map do |path, item|
      published = item.select { |key, _| METHODS.exclude?(key) || routes.include?(ApiReference::Routes.signature(key, path)) }
      [path, published] if published.keys.intersect?(METHODS)
    end.to_h
  end

  def operations(document)
    document['paths'].values.flat_map { |item| item.slice(*METHODS).values }
  end

  def used_tags(document)
    used = operations(document).flat_map { |operation| Array(operation['tags']) }.uniq
    listed = document['tags'].select { |tag| used.include?(tag['name']) }
    listed + (used - listed.pluck('name')).map { |name| { 'name' => name } }
  end

  # The menu of the page: x-menu of swagger/index.yml, without empty subjects.
  def menu(document)
    names = document['tags'].pluck('name')
    groups = document['x-menu'] || document['x-tagGroups']
    groups.filter_map do |group|
      tags = group['tags'] & names
      group.merge('tags' => tags) if tags.any?
    end
  end

  def localize(node)
    case node
    when Hash then node.to_h { |key, value| [key, localize_value(key, value)] }
    when Array then node.map { |value| localize(value) }
    when String then sample(node)
    else node
    end
  end

  # Names and addresses in the samples of the original routes.
  def sample(value)
    return @brand if value == 'Chatwoot'

    value.gsub(PRODUCT_URL, @base_url).gsub(PRODUCT_SITE, 'exemplo.com.br')
  end

  def localize_value(key, value)
    case key
    when 'summary', 'description' then value.is_a?(String) ? text(value) : localize(value)
    when 'tags', 'x-tagGroups' then value.is_a?(Array) ? value.map { |tag| localize_tag(tag) } : localize(value)
    else localize(value)
    end
  end

  # The name of a subject in a route, or a subject (or group of them) with its own texts.
  def localize_tag(tag)
    tag.is_a?(Hash) ? localize(tag).merge('name' => tag_name(tag['name'])) : tag_name(tag)
  end

  def tag_name(name)
    translations.dig('tags', name) || name
  end

  def text(value)
    with_brand(translations['texts'].fetch(value.strip, value))
  end

  def with_brand(value)
    value.gsub(PRODUCT_URL, @base_url).gsub(PRODUCT_NAME, @brand)
  end

  def translations
    @translations ||= begin
      file = YAML.safe_load(SWAGGER_DIR.join('translations/pt_BR.yml').read)
      { 'tags' => file['tags'] || {}, 'texts' => (file['texts'] || {}).transform_keys(&:strip) }
    end
  end

  # swagger/guides/NN-slug.md: the first line is the title.
  def guides
    @guides ||= SWAGGER_DIR.glob('guides/*.md').sort.map do |file|
      title, body = file.read.split("\n", 2)
      { slug: file.basename('.md').to_s.sub(/\A\d+-/, ''), title: title.delete_prefix('# ').strip,
        body: with_brand(body.gsub('{{base_url}}', @base_url)).strip }
    end
  end
end
