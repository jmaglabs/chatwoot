# Reads the export through the read-only API of the old inbox (contract in docs/inbox-history-import.md):
#   GET /totais?numero=            GET /conversas?numero=&desde=&cursor=&limite=
#   GET /conversas/:id/mensagens?cursor=&limite=      GET /anexos/:id/link -> { url, expira_em }
#   GET /nao_lidas?numero=&cursor=&limite=   (conversations with unread customer messages: ids and counts only)
# Runs on the Chatwoot server, so customer data goes straight from the API to the database and no
# export file is kept anywhere. The token comes from the environment and never goes to the log.
#
# Limits of the API: 60 calls a minute and 3,000 an hour by default (429 with Retry-After above that). The
# limits are parameters, shared by the processes that use the same key and changed while the import runs
# (InboxHistoryImport::Pace). The source keeps under them and waits what Retry-After asks, in the API and in
# the downloads.
#
# Every call, the signed download included, carries USER_AGENT: the firewall of the site blocks for 30
# minutes, on the whole site, an address that calls with the default agent of an HTTP library or with
# none, and the other services of that address (the phone system of the customer among them) stop too.
class InboxHistoryImport::Sources::Api
  USER_AGENT = 'ChatwootImportador/1.0'.freeze
  CONVERSATIONS_PAGE = 50
  MESSAGES_PAGE = 200
  UNREAD_PAGE = 200
  MAX_ATTEMPTS = 5
  # A download that keeps answering 5xx (502 arquivo_nao_entregue: the file may be gone from the storage
  # of the source) fails only that attachment after these attempts; the import goes on.
  DOWNLOAD_ATTEMPTS = 3
  # A signed attachment link that answers one of these has expired: ask a new one once.
  EXPIRED_LINK = [401, 403, 410].freeze
  # The 404 body of a file the source no longer has.
  UNAVAILABLE_ERROR = 'anexo_indisponivel'.freeze
  # A 400, or any other 404 (nao_encontrado, an id or a signed link of a number the source no longer
  # exports), on any call or download stops the whole run with SourceRefused: nothing is retried and
  # nothing is marked unavailable. The source must be told before the run starts again.
  REFUSED = [400, 404].freeze
  # The count of /totais alone can take more than 12 s on a number with 140,000 messages.
  JSON_READ_TIMEOUT = 90

  attr_reader :phone_number

  def initialize(base_url:, token:, phone_number:, since: nil, # rubocop:disable Metrics/ParameterLists
                 sleeper: ->(seconds) { sleep(seconds) }, clock: -> { Time.current }, pace: nil)
    raise ArgumentError, 'endereço da API precisa ser https' unless base_url.to_s.start_with?('https://') || Rails.env.test?
    raise ArgumentError, 'token da API vazio' if token.blank?

    @base_url = base_url.to_s.delete_suffix('/')
    @token = token
    @phone_number = phone_number
    @since = since
    @sleeper = sleeper
    @clock = clock
    @pace = pace || InboxHistoryImport::Pace.new(clock: clock, sleeper: sleeper)
  end

  def totals
    @totals ||= get_json('/totais', numero: @phone_number)
  end

  def each_conversation(&)
    paginate('/conversas', { numero: @phone_number, desde: @since, limite: CONVERSATIONS_PAGE }.compact) do |item|
      yield item.except('mensagens')
    end
  end

  def messages(conversation_id)
    [].tap do |items|
      paginate("/conversas/#{ERB::Util.url_encode(conversation_id.to_s)}/mensagens", limite: MESSAGES_PAGE) { |item| items << item }
    end
  end

  # Conversations an agent has not read in the source: { conversa_id, nao_lidas, primeira_nao_lida_id, situacao }.
  def each_unread(&)
    paginate('/nao_lidas', { numero: @phone_number, limite: UNREAD_PAGE }, &)
  end

  def open_attachment(attachment, &)
    renewed = false
    begin
      link = attachment_link(attachment[:external_id])
      download(link['url']) do |result|
        yield result.tempfile, result.content_type, attachment[:filename] || result.filename
      end
    rescue SafeFetch::HttpError => e
      raise InboxHistoryImport::AttachmentUnavailable if unavailable?(e)

      refuse!(e, 'arquivo') if REFUSED.include?(e.status)

      raise unless EXPIRED_LINK.include?(e.status) && !renewed

      renewed = true
      retry
    end
  end

  private

  def attachment_link(id)
    get_json("/anexos/#{ERB::Util.url_encode(id.to_s)}/link")
  rescue SafeFetch::HttpError => e
    raise InboxHistoryImport::AttachmentUnavailable if unavailable?(e)

    raise
  end

  def refuse!(error, what)
    raise InboxHistoryImport::SourceRefused,
          "a exportação recusou #{what} (HTTP #{error.status}): pare e avise a origem; o número pode ter saído da lista"
  end

  def unavailable?(error)
    return false unless error.status == 404

    JSON.parse(error.response_body.to_s)['error'] == UNAVAILABLE_ERROR
  rescue JSON::ParserError, TypeError
    false
  end

  # The signed link goes as it came, with no Authorization (the signature is in the address).
  def download(url, &)
    attempts = 0
    begin
      attempts += 1
      @pace.throttle!(:download)
      SafeFetch.fetch(url, validate_content_type: false, headers: { 'User-Agent' => USER_AGENT }, &)
    rescue SafeFetch::HttpError => e
      raise unless retry_download?(e, attempts)

      @sleeper.call(retry_after(e) || (2**attempts))
      retry
    rescue SafeFetch::FetchError
      raise unless attempts < DOWNLOAD_ATTEMPTS

      @sleeper.call(2**attempts)
      retry
    end
  end

  def retry_download?(error, attempts)
    return attempts < MAX_ATTEMPTS if error.status == 429

    error.status.to_i >= 500 && attempts < DOWNLOAD_ATTEMPTS
  end

  def paginate(path, params, &)
    cursor = nil
    loop do
      page = get_json(path, params.merge(cursor: cursor).compact)
      Array(page['itens']).each(&)
      cursor = page['proximo_cursor'].presence
      break if cursor.nil?
    end
  end

  def get_json(path, params = {})
    attempts = 0
    begin
      attempts += 1
      @pace.throttle!
      timed_fetch_json(path, params)
    rescue SafeFetch::HttpError => e
      @pace.degrade!("HTTP #{e.status}") if e.status.to_i >= 500
      raise unless retry_json?(e, path, attempts)

      @sleeper.call(retry_after(e) || (2**attempts))
      retry
    rescue SafeFetch::FetchError
      raise unless attempts < MAX_ATTEMPTS

      @sleeper.call(2**attempts)
      retry
    end
  end

  # 429 and 5xx are tried again; a refusal stops the run (an anexo_indisponivel goes up as it is).
  def retry_json?(error, path, attempts)
    refuse!(error, path.split('/')[1]) if REFUSED.include?(error.status) && !unavailable?(error)

    attempts < MAX_ATTEMPTS && (error.status == 429 || error.status >= 500)
  end

  # The count of /totais is slow by nature and does not count as a slow answer.
  def timed_fetch_json(path, params)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    result = fetch_json(path, params)
    @pace.answered_in(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) unless path == '/totais'
    result
  end

  def fetch_json(path, params)
    url = "#{@base_url}#{path}"
    url = "#{url}?#{params.to_query}" if params.present?
    headers = { 'Authorization' => "Bearer #{@token}", 'Accept' => 'application/json', 'User-Agent' => USER_AGENT }
    SafeFetch.fetch(url, validate_content_type: false, headers: headers, sensitive_headers: %w[authorization],
                         read_timeout: JSON_READ_TIMEOUT) do |result|
      JSON.parse(result.tempfile.read)
    end
  end

  # Seconds or an HTTP date. The X-RateLimit-* headers show another limit (the general one per address)
  # and are not used to wait.
  def retry_after(error)
    value = Array(error.response_headers&.dig('retry-after')).first.to_s.strip
    seconds = value.match?(/\A\d+\z/) ? value.to_i : http_date_wait(value)
    seconds&.clamp(1, 3600)
  end

  def http_date_wait(value)
    return if value.empty?

    (Time.httpdate(value) - @clock.call).ceil
  rescue ArgumentError
    nil
  end
end
