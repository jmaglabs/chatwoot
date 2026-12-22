# Leads > Buscar empresas: a person searches companies in Google Maps with the
# Serper.dev key of the account (Configurações > Integrações > Serper.dev) and
# turns the ones they choose into leads. No AI call and nothing is sent to anyone.
#
# Same rules as the Prospector of the Equipe de IA: each Serper call is one
# CrmAiUsage row and counts in the monthly limit of the key; the leads are
# created by Crm::AiTeam::Prospector::Leads, leaving out phones already in the
# contacts or in the Lista de bloqueio. Here a site already in the contacts is
# left out too.
#
#   search = Crm::Leads::CompanySearch.new(account, user: user)
#   search.search('clínicas odontológicas em Niterói', page: 1)  # => { places: [...], has_more: true }
#   search.create_leads('clínicas odontológicas em Niterói', [{ name: ..., phone: ... }])
class Crm::Leads::CompanySearch
  PROVIDER = Crm::AiTeam::Agents::Prospector::PROVIDER
  ORIGIN = 'Serper/Busca manual'.freeze
  MIN_QUERY = 3
  MAX_QUERY = Crm::AiTeam::Prospector::Request::MAX_QUERY
  MAX_PAGE = 10
  LEAD_FIELDS = Crm::AiTeam::Agents::Prospector::LEAD_FIELDS.map(&:to_s).freeze
  SIZES = { 'name' => 120, 'website' => 300, 'address' => 200, 'category' => 80 }.freeze
  # Sites shared by many companies (social networks, link pages, WhatsApp links,
  # short links): there the profile in the path tells one company from another.
  SHARED_HOSTS = %w[instagram.com facebook.com fb.com linktr.ee wa.me whatsapp.com linkedin.com tiktok.com x.com twitter.com
                    youtube.com google.com g.page goo.gl bit.ly].freeze

  # code: no_key, monthly_limit, query_too_short, too_many or one of Crm::Ai::WebSearch::Provider::CODES.
  class Error < StandardError
    attr_reader :code

    def initialize(code)
      @code = code.to_s
      super(@code)
    end
  end

  def initialize(account, user:)
    @account = account
    @user = user
  end

  # What the screen shows before a search: is there a key, and the searches of the month.
  def usage
    { key_present: key.present?, searches_this_month: key&.searches_this_month || 0, monthly_limit: key&.monthly_limit }
  end

  def search(query, page: 1)
    query = clean_query(query)
    raise Error, 'query_too_short' if query.length < MIN_QUERY

    page = page.to_i.clamp(1, MAX_PAGE)
    places = fetch(usable_key!, query, page)
    sites = existing_sites(places.map(&:website))
    { query: query, page: page, places: places.map { |place| place_json(place, sites) },
      has_more: page < MAX_PAGE && places.size >= Crm::Ai::WebSearch::Serper::PLACES_PER_PAGE }
  end

  # The companies the person chose, as the search returned them. skipped_leads
  # says which were left out (index in the given list) and why.
  def create_leads(query, leads)
    raise Error, 'too_many' if Array(leads).size > Crm::AiTeam::Prospector::Leads::MAX

    leads = Array(leads).map { |lead| clean_lead(lead) }
    sites = existing_sites(leads.pluck('website'))
    by_site, others = leads.each_with_index.partition { |lead, _| sites.include?(site_key(lead['website'])) }
    result = create_others(query, others)
    by_site.each { |lead, index| skip(result, lead, index, 'existing') }
    result['skipped_leads'].sort_by! { |item| item['index'] }
    result
  end

  private

  # others: [lead, its index in the list of the person].
  def create_others(query, others)
    leads = others.map(&:first)
    result = Crm::AiTeam::Prospector::Leads.new(@account, query: clean_query(query), leads: leads, origin: ORIGIN, user: @user).create
    result['skipped_leads'].each { |item| item['index'] = others[item['index']].last }
    result
  end

  def skip(result, lead, index, reason)
    result['skipped'][reason] += 1
    result['skipped_leads'] << { 'index' => index, 'name' => lead['name'].to_s.first(120), 'reason' => reason }
  end

  def key
    return @key if defined?(@key)

    @key = CrmAiWebSearchKey.usable.find_by(account_id: @account.id, provider: PROVIDER)
  end

  def usable_key!
    raise Error, 'no_key' if key.nil?
    raise Error, 'monthly_limit' if key.monthly_limit_reached?

    key
  end

  def fetch(web_search_key, query, page)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    places = Crm::Ai::WebSearch::Serper.new(web_search_key.api_key).places(query, page: page)
    record('ok', started)
    places
  rescue Crm::Ai::WebSearch::Provider::Error => e
    record('error', started, e.code)
    raise Error, e.code
  end

  # Like the Prospector, with the person as the source.
  def record(status, started, error_code = nil)
    CrmAiUsage.create!(account_id: @account.id, feature: Crm::Ai::WebSearch::FEATURE, provider: PROVIDER, status: status,
                       error_code: error_code, source_type: 'User', source_id: @user&.id, cost_cents: 0,
                       latency_ms: ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round)
  end

  # status: new, existing (phone or site already in the contacts) or blacklist.
  def place_json(place, sites)
    phone = Crm::AiTeam::Prospector::Phone.e164(place.phone)
    { name: place.name, phone: phone, phone_display: place.phone, website: place.website, address: place.address,
      category: place.category, rating: place.rating, reviews: place.reviews, status: status_of(phone, place.website, sites) }
  end

  def status_of(phone, website, sites)
    return 'existing' if phone && Crm::AiTeam::Prospector::Phone.existing?(@account, phone)
    return 'blacklist' if phone && Crm::AiTeam::Prospector::Phone.blacklisted?(@account, phone)
    return 'existing' if sites.include?(site_key(website))

    'new'
  end

  # The sites (see site_key) of these addresses that a contact of the account
  # already has, in one query. The query may bring a few more; site_key decides.
  def existing_sites(websites)
    sites = websites.filter_map { |website| site_key(website) }.uniq
    return Set.new if sites.empty?

    pattern = "^(https?://)?([a-z0-9-]+\\.)*(#{sites.map { |site| Regexp.escape(site) }.join('|')})([/:?#]|$)"
    Contact.where(account_id: @account.id).where("contacts.additional_attributes->>'website' ~* ?", pattern)
           .pluck(Arel.sql("contacts.additional_attributes->>'website'"))
           .filter_map { |website| site_key(website) }
           .to_set
  end

  # What tells one company's site from another: the host without www
  # (clinica.com.br), or on a shared host the host and the profile path
  # (instagram.com/clinica-a). nil without a site or with only the shared host.
  def site_key(url)
    url = url.to_s.strip
    uri = URI.parse(url.match?(%r{\A[a-z]+://}i) ? url : "http://#{url}")
    host = uri.host.to_s.downcase.delete_prefix('www.').presence
    shared = shared_host(host)
    return host unless shared

    path = uri.path.to_s.downcase.sub(%r{/+\z}, '').presence
    path && "#{shared}#{path}"
  rescue URI::InvalidURIError
    nil
  end

  # m.facebook.com and facebook.com are the same shared site.
  def shared_host(host)
    return if host.nil?

    SHARED_HOSTS.find { |shared| host == shared || host.end_with?(".#{shared}") }
  end

  def clean_query(query)
    query.to_s.squish.first(MAX_QUERY)
  end

  def clean_lead(lead)
    lead = lead.to_h.stringify_keys.slice(*LEAD_FIELDS)
    SIZES.each { |field, size| lead[field] = lead[field].to_s.squish.first(size).presence }
    lead['website'] = nil unless lead['website'].to_s.match?(%r{\Ahttps?://}i)
    lead['phone'] = Crm::AiTeam::Prospector::Phone.e164(lead['phone'])
    lead.merge(numbers(lead)).compact
  end

  def numbers(lead)
    { 'rating' => lead['rating'].presence&.to_f, 'reviews' => lead['reviews'].presence&.to_i }
  end
end
