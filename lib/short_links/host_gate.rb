# On the address of the short links (ShortLinks) nothing of the product is served: no panel, no
# login, no API, no files, no realtime. A link and the bare address go on to Rails by an inner path
# that only this gate opens (see config/routes.rb); everything else is "not found" right here.
# It sits before the files and the routes (config/application.rb).
#
# A request is of that address when the Host or a forwarded host says so. Being here only takes
# away, so a made-up header gains nothing.
class ShortLinks::HostGate
  FLAG = 'short_links.gate'.freeze
  INNER = '/short-links-gate'.freeze
  SLUG = %r{\A/([A-Za-z0-9_-]{1,64})/?\z}
  # What goes on of what came after the question mark: the plain pairs, as a click id of an ad is.
  # The rest stays here, so a percent sign, a broken accent or a list there never stops a link.
  PLAIN_PAIR = /\A[A-Za-z0-9_]{1,32}=[A-Za-z0-9_.~-]{1,512}\z/
  MAX_PAIRS = 20
  UNREAD = %w[HTTP_ACCEPT CONTENT_TYPE].freeze
  READS = %w[GET HEAD].freeze
  # Previews of the links in other apps need to read them; what keeps them out of searches is X-Robots-Tag.
  ROBOTS = "User-agent: *\nDisallow:\n".freeze
  HEADERS = { 'content-type' => 'text/plain; charset=utf-8', 'cache-control' => 'no-store', 'x-robots-tag' => 'noindex, nofollow' }.freeze

  def initialize(app)
    @app = app
  end

  def call(env)
    return @app.call(env) unless ShortLinks.enabled? && links_host?(env)

    path = env['PATH_INFO'].to_s
    return refuse(env) unless READS.include?(env['REQUEST_METHOD'])
    return plain(200, ROBOTS, env) if path == '/robots.txt'

    inner = inner_path(path)
    inner ? pass(env, inner) : refuse(env)
  end

  private

  def links_host?(env)
    forwarded = env['HTTP_X_FORWARDED_HOST'].to_s.split(',')
    [env['HTTP_HOST'], *forwarded].any? { |name| ShortLinks.host?(name) }
  end

  def inner_path(path)
    return INNER if ['', '/'].include?(path)

    slug = path[SLUG, 1]
    "#{INNER}/#{slug.downcase}" if slug
  end

  # A link opens the same way for whatever asks: the kind of answer that was asked for and what was
  # sent along are not read, so a strange one never stops a link either.
  def pass(env, inner)
    query = plain_query(env['QUERY_STRING'])
    full = query.empty? ? inner : "#{inner}?#{query}"
    env[FLAG] = true
    env['SCRIPT_NAME'] = ''
    env['PATH_INFO'] = inner
    env['QUERY_STRING'] = query
    env['REQUEST_URI'] = full
    env['ORIGINAL_FULLPATH'] = full
    UNREAD.each { |header| env.delete(header) }
    @app.call(env)
  end

  def plain_query(query)
    query.to_s.b.split('&').grep(PLAIN_PAIR).first(MAX_PAIRS).join('&')
  end

  def refuse(env)
    plain(404, "Not found\n", env)
  end

  def plain(status, text, env)
    body = env['REQUEST_METHOD'] == 'HEAD' ? [] : [text]
    [status, HEADERS.merge('content-length' => text.bytesize.to_s), body]
  end
end
