# One page of a folder of the provider, newest first. The order comes from the
# date each email arrived (INTERNALDATE): emails moved into a folder take the
# last places of its own order. Reading the dates of a whole folder takes a
# while, so the ordered list is kept until the folder changes.
class Webmail::Remote::MessageList
  PER_PAGE = 25
  # Bigger folders follow the folder's own order; the page tells the person.
  MAX_ORDERED = 10_000
  INDEX_TTL = 10.minutes
  MIN_SEARCH_TERM = 2

  HEADER_FIELDS = 'BODY.PEEK[HEADER.FIELDS (FROM TO SUBJECT DATE CONTENT-TYPE)]'.freeze
  ROW_ATTRIBUTES = ['UID', 'FLAGS', 'INTERNALDATE', HEADER_FIELDS].freeze

  attr_reader :total, :page, :searched_terms, :rows

  def initialize(inbox, folder, page: 1, query: nil)
    @inbox = inbox
    @folder = folder
    @page = page
    @query = query.to_s.strip
    @cache = Webmail::Remote::Cache.new(inbox)
  end

  def perform
    Webmail::Remote::Client.open(@inbox) do |client|
      @client = client
      @mailbox = client.examine(@folder.imap_name)
      @rows = load_rows
    end
    self
  end

  def approximate_order?
    @mailbox.total > MAX_ORDERED
  end

  private

  def load_rows
    return newest_by_position if @query.blank? && approximate_order?

    uids = @query.present? ? found_uids : ordered_uids
    @total = uids.size
    fetch_rows(uids.slice((page - 1) * PER_PAGE, PER_PAGE))
  end

  def newest_by_position
    @total = @mailbox.total
    last = @total - ((page - 1) * PER_PAGE)
    return [] if last < 1

    @client.fetch([last - PER_PAGE + 1, 1].max..last, ROW_ATTRIBUTES).sort_by { |data| -data.seqno }.map { |data| row(data) }
  end

  # Emails deleted meanwhile are not in the answer.
  def fetch_rows(uids)
    return [] if uids.blank?

    found = @client.uid_fetch(uids, ROW_ATTRIBUTES).index_by(&:uid)
    uids.filter_map { |uid| found[uid] }.map { |data| row(data) }
  end

  def ordered_uids
    return [] if @mailbox.total.zero?

    remember("INDEX::#{@folder.id}") do
      dates = @client.fetch(1..@mailbox.total, %w[UID INTERNALDATE])
      dates.sort_by { |data| [data.internaldate.to_i, data.uid] }.reverse.map(&:uid)
    end
  end

  def found_uids
    found = remember("SEARCH::#{@folder.id}::#{Digest::SHA256.hexdigest(@query).first(16)}") { search }
    @searched_terms = found['terms']
    approximate_order? ? found['uids'].sort.reverse : ordered_uids & found['uids']
  end

  def search
    { 'uids' => @client.uid_search(criteria([@query]), @query.ascii_only? ? nil : 'UTF-8') }
  rescue Net::IMAP::NoResponseError, Net::IMAP::BadResponseError
    raise if @query.ascii_only?

    search_without_accents
  end

  # Outlook refuses searches with accents. The pieces without them still find
  # the email ("promo" for "promoção"), along with some others, so the page
  # says what was searched.
  def search_without_accents
    raise Webmail::Remote::Error, :remote_search_accents if ascii_terms.empty?

    { 'uids' => @client.uid_search(criteria(ascii_terms)), 'terms' => ascii_terms }
  end

  def ascii_terms
    @query.unicode_normalize(:nfc).split(/[^\x21-\x7e]+/).select { |term| term.length >= MIN_SEARCH_TERM }.uniq
  end

  def criteria(terms)
    terms.flat_map { |term| ['OR', 'OR', 'SUBJECT', term, 'FROM', term, 'TO', term] }
  end

  # Valid while the folder has the same emails.
  def remember(name)
    state = @mailbox.to_a
    saved = @cache.read(name)
    return saved['value'] if saved && saved['state'] == state

    yield.tap { |value| @cache.write(name, { state: state, value: value }, expires_in: INDEX_TTL) }
  end

  def row(data)
    header = data.attr.find { |name, _value| name.start_with?('BODY[HEADER.FIELDS') }&.last
    Webmail::Remote::MessageRow.new(data, Mail.read_from_string(header.to_s), @mailbox.uid_validity)
  end
end
