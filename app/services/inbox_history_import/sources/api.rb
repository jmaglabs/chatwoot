# Reads the export through the read-only API of the old inbox (contract in docs/inbox-history-import.md):
#   GET /totais?numero=            GET /conversas?numero=&desde=&cursor=&limite=
#   GET /conversas/:id/mensagens?cursor=&limite=      GET /anexos/:id/link -> { url, expira_em }
# Runs on the Chatwoot server, so customer data goes straight from the API to the database and no
# export file is kept anywhere. The token comes from the environment and never goes to the log.
#
# Limits of the API: 60 calls a minute and 3,000 an hour (429 with Retry-After above that). The source
# keeps under both and waits what Retry-After asks.
class InboxHistoryImport::Sources::Api
  PER_MINUTE = 60
  PER_HOUR = 3000
  CONVERSATIONS_PAGE = 50
  MESSAGES_PAGE = 200
  MAX_ATTEMPTS = 5
  # A signed attachment link that answers one of these has expired: ask a new one once.
  EXPIRED_LINK = [401, 403, 410].freeze
  # The 404 body of a file the source no longer has. Any other 404 (e.g. nao_encontrado, an id that is
  # not of this number) is an error and counts as a failed attachment.
  UNAVAILABLE_ERROR = 'anexo_indisponivel'.freeze

  attr_reader :phone_number

  def initialize(base_url:, token:, phone_number:, since: nil, # rubocop:disable Metrics/ParameterLists
                 sleeper: ->(seconds) { sleep(seconds) }, clock: -> { Time.current })
    raise ArgumentError, 'endereço da API precisa ser https' unless base_url.to_s.start_with?('https://') || Rails.env.test?
    raise ArgumentError, 'token da API vazio' if token.blank?

    @base_url = base_url.to_s.delete_suffix('/')
    @token = token
    @phone_number = phone_number
    @since = since
    @sleeper = sleeper
    @clock = clock
    @calls = []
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

  def open_attachment(attachment, &)
    renewed = false
    begin
      link = attachment_link(attachment[:external_id])
      throttle!
      SafeFetch.fetch(link['url'], validate_content_type: false) do |result|
        yield result.tempfile, result.content_type, attachment[:filename] || result.filename
      end
    rescue SafeFetch::HttpError => e
      raise InboxHistoryImport::AttachmentUnavailable if unavailable?(e)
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

  def unavailable?(error)
    return false unless error.status == 404

    JSON.parse(error.response_body.to_s)['error'] == UNAVAILABLE_ERROR
  rescue JSON::ParserError, TypeError
    false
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
      throttle!
      fetch_json(path, params)
    rescue SafeFetch::HttpError => e
      raise unless attempts < MAX_ATTEMPTS && (e.status == 429 || e.status >= 500)

      @sleeper.call(retry_after(e) || (2**attempts))
      retry
    rescue SafeFetch::FetchError
      raise unless attempts < MAX_ATTEMPTS

      @sleeper.call(2**attempts)
      retry
    end
  end

  def fetch_json(path, params)
    url = "#{@base_url}#{path}"
    url = "#{url}?#{params.to_query}" if params.present?
    SafeFetch.fetch(url, validate_content_type: false, headers: { 'Authorization' => "Bearer #{@token}", 'Accept' => 'application/json' },
                         sensitive_headers: %w[authorization]) do |result|
      JSON.parse(result.tempfile.read)
    end
  end

  def retry_after(error)
    value = Array(error.response_headers&.dig('retry-after')).first
    value.to_s.match?(/\A\d+\z/) ? value.to_i.clamp(1, 3600) : nil
  end

  # Keeps under 60 calls in any minute and 3,000 in any hour.
  def throttle!
    now = @clock.call
    @calls.reject! { |at| at <= now - 1.hour }
    wait = [window_wait(now, 1.minute, PER_MINUTE), window_wait(now, 1.hour, PER_HOUR)].max
    if wait.positive?
      @sleeper.call(wait)
      now = @clock.call
    end
    @calls << now
  end

  def window_wait(now, window, limit)
    recent = @calls.select { |at| at > now - window }
    return 0 if recent.size < limit

    (recent[-limit] + window - now).to_f.ceil(2)
  end
end
