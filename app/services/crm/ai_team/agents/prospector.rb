# Prospector: finds companies that match what the person asked ("Ache 50
# clínicas odontológicas em Niterói com site e telefone") in Google Maps,
# through the Serper.dev key of the account (Configurações >
# Integrações > Serper.dev, also in Configurações da IA). No AI call: the words are read by
# Crm::AiTeam::Prospector::Request.
#
# It never sends anything to anyone. On "Só sugere" (the default) it proposes
# the list and a person taps "Criar os N leads"; on "Age com limite" (within
# business hours when set) and "Automático" it creates the leads alone while
# the leads it created today and this month stay within the limits of the
# agent, else it proposes.
#
# Left out of the list: companies whose phone is already in the contacts or in
# the Lista de bloqueio, repeated places and, when asked "com site" or "com
# telefone", the ones without it. Each Serper call is one CrmAiUsage row and
# counts in the monthly limit of the key.
class Crm::AiTeam::Agents::Prospector
  KIND = 'prospector'.freeze
  PROVIDER = 'serper'.freeze
  MAX_PAGES = 6
  # Companies written in the message; the full list is behind "Ver lista".
  SHOWN = 10
  LEAD_FIELDS = %i[name phone website address category rating reviews].freeze

  def initialize(account:, user:)
    @account = account
    @user = user
  end

  def answer(question, **)
    key = CrmAiWebSearchKey.usable.find_by(account_id: @account.id, provider: PROVIDER)
    return blocked('no_key') if key.nil?
    return blocked('monthly_limit') if key.monthly_limit_reached?

    request = Crm::AiTeam::Prospector::Request.parse(question)
    return blocked('need_words', status: 'ok') if request.query.length < 3

    found = search(key, request)
    return blocked(service_failure, status: 'error') if found.nil?
    return nothing_found(request) if found.empty?

    create_alone(request, found) || propose(request, found)
  end

  private

  def agent
    @agent ||= CrmAiTeamAgent.for(@account, KIND)
  end

  # nil when the first page failed; else the leads (at most request.count).
  def search(key, request)
    service = Crm::Ai::WebSearch::Serper.new(key.api_key)
    @skipped = Hash.new(0)
    found = {}
    (1..MAX_PAGES).each do |page|
      break unless more_pages?(key, request, found, page)

      places = fetch(service, request.query, page)
      break if places.nil? || add_page(places, request, found) < Crm::Ai::WebSearch::Serper::PLACES_PER_PAGE
    end
    @first_page_failed ? nil : found.values
  end

  # The next page only while leads are missing and, after the first, the key is within its monthly limit.
  def more_pages?(key, request, found, page)
    found.size < request.count && (page == 1 || !key.monthly_limit_reached?)
  end

  # How many places the page had: a short page is the last one.
  def add_page(places, request, found)
    places.each { |place| keep(place, request, found) if found.size < request.count }
    places.size
  end

  def fetch(service, query, page)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    places = service.places(query, page: page)
    record('ok', started)
    places
  rescue Crm::Ai::WebSearch::Provider::Error => e
    @error_code = e.code
    @first_page_failed = page == 1
    record('error', started, e.code)
    nil
  end

  def record(status, started, error_code = nil)
    CrmAiUsage.create!(account_id: @account.id, feature: Crm::Ai::WebSearch::FEATURE, provider: PROVIDER, status: status,
                       error_code: error_code, source_type: 'CrmAiTeamAgent', source_id: agent.id, cost_cents: 0,
                       latency_ms: ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round)
  end

  def keep(place, request, found)
    phone = Crm::AiTeam::Prospector::Phone.e164(place.phone)
    reason = skip_reason(place, phone, request)
    return @skipped[reason] += 1 if reason

    id = phone || place.cid || place.name.downcase
    return @skipped['repeated'] += 1 if found.key?(id)

    found[id] = { name: place.name, phone: phone, website: place.website, address: place.address, category: place.category,
                  rating: place.rating, reviews: place.reviews }.compact
  end

  def skip_reason(place, phone, request)
    missing = missing_field(place, phone, request)
    return missing if missing || phone.nil?
    return 'existing' if Crm::AiTeam::Prospector::Phone.existing?(@account, phone)

    'blacklist' if Crm::AiTeam::Prospector::Phone.blacklisted?(@account, phone)
  end

  # "com telefone" / "com site" in the request.
  def missing_field(place, phone, request)
    return 'no_phone' if request.need_phone && phone.nil?

    'no_site' if request.need_site && place.website.nil?
  end

  # nil when a person has to approve. Counted and created inside one lock, so that
  # requests at the same moment never pass the limits of the agent together.
  def create_alone(request, found)
    return unless agent.acts_alone_now?

    CrmAiTeamAgent.one_at_a_time(@account, KIND) { create_now(request, found) if within_limits?(found.size) }
  end

  # The leads the Prospector created today and this month, plus these, stay within the limits of the agent.
  def within_limits?(count)
    today = Time.current.in_time_zone(Crm::AiTeam.timezone(@account)).beginning_of_day
    created_since(today) + count <= agent.daily_limit &&
      created_since(Crm::Ai::Budget.new(@account).month_range.first) + count <= agent.monthly_limit
  end

  # Leads a person created in Leads > Buscar empresas (marked_by) do not count.
  def created_since(time)
    CrmLeadMark.where(account_id: @account.id, origin: 'prospector', marked_by_id: nil).where(created_at: time..).count
  end

  def propose(request, found)
    Crm::AiTeam::Reply.new(
      content: [found_text(request, found), t('proposal_note', count: found.size)].join("\n\n"),
      actions: [
        { type: 'approve', label: t('actions.create', count: found.size) },
        { type: 'list', label: t('actions.list'), items: found },
        { type: 'reject', label: t('actions.reject') }
      ],
      activity_kind: 'proposal', activity_status: 'proposed', payload: payload(request, found)
    )
  end

  def create_now(request, found)
    result = Crm::AiTeam::Prospector::Leads.new(@account, query: request.query, leads: found).create
    Crm::AiTeam::Reply.new(
      content: [found_text(request, found), t('created_alone', count: result['created'])].join("\n\n"),
      actions: [{ type: 'list', label: t('actions.list'), items: found }, leads_link],
      activity_kind: 'action', activity_status: 'done', payload: payload(request, found), result: result
    )
  end

  def payload(request, found)
    { query: request.query, count: request.count, need_site: request.need_site, need_phone: request.need_phone,
      leads: found, skipped: @skipped.to_h }
  end

  def found_text(request, found)
    lines = [t('found', count: found.size, query: request.query)]
    lines += found.first(SHOWN).map { |lead| "- #{lead_line(lead)}" }
    lines << t('more', count: found.size - SHOWN) if found.size > SHOWN
    lines << skipped_text if @skipped.any?
    lines << t('public_data')
    lines.join("\n")
  end

  def lead_line(lead)
    ["**#{markdown_safe(lead[:name])}**", lead[:phone], lead[:website] && markdown_safe(lead[:website])].compact.join(' · ')
  end

  # The names come from Google Maps: never let them become links or formatting.
  def markdown_safe(text)
    text.to_s.gsub(/[\\`*_\[\]<>|#]/) { |char| "\\#{char}" }
  end

  def skipped_text
    parts = @skipped.map { |reason, count| t("skipped.#{reason}", count: count) }
    t('skipped.title', list: parts.to_sentence(locale: I18n.locale))
  end

  def nothing_found(request)
    content = [t('none', query: request.query), (skipped_text if @skipped.any?)].compact.join("\n\n")
    Crm::AiTeam::Reply.new(content: content, payload: { query: request.query, skipped: @skipped.to_h })
  end

  # Without the Serper key, over its limit, or a request without the place.
  def blocked(reason, status: 'blocked')
    actions = %w[no_key monthly_limit].include?(reason) ? [settings_link] : []
    Crm::AiTeam::Reply.new(content: t("blocked.#{reason}"), actions: actions, status: status,
                           error_code: (reason unless reason == 'need_words'))
  end

  # What the screen says when Serper failed: the key, the credits, too many calls or anything else.
  def service_failure
    %w[invalid_key no_credits rate_limited].include?(@error_code) ? @error_code : 'failed'
  end

  def settings_link
    { type: 'link', label: t('actions.open_settings'), route: 'settings_ai' }
  end

  def leads_link
    { type: 'link', label: t('actions.open_leads'), route: 'leads_dashboard_index' }
  end

  def t(key, **)
    I18n.t("crm_ai_team.prospector.#{key}", **)
  end
end
