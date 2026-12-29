# Registro de atividades: everything people and the AI did in the account, in one list, newest first, read from
# the tables that already keep it. What has no table of its own is in the audits (AuditLogs::Recorder, LogsActivity).
#
# Each source (ActivityLog::Sources) gives the keys of its newest rows after the cursor; the page keeps the
# newest of all of them, and only those rows are loaded. So a page is exact at any depth and every page costs the same.
#
#   log = ActivityLog::Timeline.new(account, period: from...to, type: 'sales', who: 'user-3', cursor: nil)
#   # settings only: query: 'text', records: ['Team'] (see AuditLogs::Search)
#   log.rows        # => [{ id:, type:, kind:, at:, actor:, data: }]
#   log.next_cursor # => nil at the end
class ActivityLog::Timeline
  PER_PAGE = 50
  # In the order of the choice "Tipo".
  TYPES = {
    'service' => 'ActivityLog::Sources::Service',
    'calls' => 'ActivityLog::Sources::Calls',
    'sales' => 'ActivityLog::Sources::Sales',
    'ai_work' => 'ActivityLog::Sources::AiWork',
    'social' => 'ActivityLog::Sources::Social',
    'settings' => 'ActivityLog::Sources::Settings'
  }.freeze

  # Exclusões: only what was deleted, a part of the settings.
  DELETIONS = 'deletions'.freeze

  Key = Struct.new(:at, :rank, :id)

  def initialize(account, period:, **filters)
    @account = account
    @period = period
    deletions = filters[:type] == DELETIONS
    @type = deletions ? 'settings' : filters[:type].presence_in(TYPES.keys)
    @who = ActivityLog::Who.parse(filters[:who])
    @settings = { query: filters[:query], types: filters[:records], deletions: deletions }
    @cursor = ActivityLog::Cursor.parse(filters[:cursor])
  end

  def rows
    page = keys.first(PER_PAGE)
    loaded = page.group_by(&:rank).to_h { |rank, list| [rank, sources[rank].last.rows(list.map(&:id))] }
    page.filter_map do |key|
      type, source = sources[key.rank]
      row = loaded[key.rank][key.id]
      row && { id: "#{source.name}-#{key.id}", type: type, at: key.at, **row, actor: row[:actor]&.to_h }
    end
  end

  def next_cursor
    return if keys.size <= PER_PAGE

    last = keys[PER_PAGE - 1]
    ActivityLog::Cursor.new(last.at, last.rank, last.id).to_s
  end

  private

  # [type, source]: the place in this list is part of the cursor.
  def sources
    @sources ||= TYPES.flat_map { |type, name| name.constantize.new(@account, **@settings).all.map { |source| [type, source] } }
  end

  def keys
    @keys ||= sources.each_with_index.flat_map { |(type, source), rank| keys_of(type, source, rank) }
                     .sort_by { |key| [-key.at.to_r, key.rank, -key.id] }.first(PER_PAGE + 1)
  end

  def keys_of(type, source, rank)
    return [] if @type && @type != type

    source.keys(period: @period, who: @who, limit: PER_PAGE + 1, position: source.position(@cursor, rank))
          .map { |at, id| Key.new(at, rank, id) }
  end
end
