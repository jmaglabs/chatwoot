# Pace of the calls to the export API, shared by every import process that uses the same key of the
# API (the limit of the source is per key, not per process) and changed while the import runs.
#
# The limits come, in this order, from the settings saved by `rake inbox_history:pace` (Redis), from the
# environment (RITMO_POR_MIN, RITMO_POR_HORA, RITMO_POR_DIA, RITMO_DOWNLOAD_POR_MIN) or from the
# defaults (60 a minute, 3,000 an hour, no daily limit, downloads counted with the API calls). Every
# value is capped by CEILINGS, the most the source allows. A download has its own budget only when
# download_per_minute is set (the signed link is served apart from the API key).
#
# A 5xx of the API, or SLOW_STREAK slow answers in a row, marks the pace degraded: every process drops to
# DEGRADED_PER_MINUTE at once, and the processes started with RITMO_PARAR_SE_DEGRADADO=1 stop (SourceSlow),
# so only one number goes on. It stays degraded until `rake inbox_history:pace LIMPAR_DEGRADADO=1`.
class InboxHistoryImport::Pace
  DEFAULTS = { per_minute: 60, per_hour: 3000, per_day: nil, download_per_minute: nil }.freeze
  CEILINGS = { per_minute: 240, per_hour: 12_000, per_day: 100_000, download_per_minute: 120 }.freeze
  ENV_KEYS = { per_minute: 'RITMO_POR_MIN', per_hour: 'RITMO_POR_HORA', per_day: 'RITMO_POR_DIA',
               download_per_minute: 'RITMO_DOWNLOAD_POR_MIN' }.freeze
  WINDOWS = { per_minute: 60, per_hour: 3600, per_day: 86_400 }.freeze
  DEGRADED_PER_MINUTE = 60
  SLOW_STREAK = 3
  DEGRADED_TTL = 7.days.to_i

  attr_reader :name

  def initialize(name: ENV.fetch('RITMO_CHAVE', 'v3'), clock: -> { Time.current }, sleeper: ->(seconds) { sleep(seconds) },
                 stop_when_degraded: ActiveModel::Type::Boolean.new.cast(ENV.fetch('RITMO_PARAR_SE_DEGRADADO', 'false')),
                 slow_seconds: ENV.fetch('RITMO_LENTO_SEGUNDOS', '30').to_f)
    @name = name
    @clock = clock
    @sleeper = sleeper
    @stop_when_degraded = stop_when_degraded
    @slow_seconds = slow_seconds
    @slow_streak = 0
  end

  # Waits until a call fits every limit of its bucket (:api or :download), then takes the slot.
  def throttle!(bucket = :api)
    loop do
      stop_if_degraded!
      wait = acquire(bucket)
      break unless wait.positive?

      @sleeper.call(wait)
    end
  end

  def limits
    saved = redis { |conn| conn.hgetall(key('SETTINGS')) }
    values = DEFAULTS.to_h do |limit, default|
      [limit, capped(limit, saved[limit.to_s].presence || ENV[ENV_KEYS[limit]].presence || default)]
    end
    values[:per_minute] = [values[:per_minute], DEGRADED_PER_MINUTE].min if degraded
    values
  end

  def update!(**values)
    values = values.compact.transform_values(&:to_s).select { |limit, _| DEFAULTS.key?(limit) }
    redis { |conn| conn.hset(key('SETTINGS'), values) } if values.any?
  end

  def reset!
    redis { |conn| conn.del(key('SETTINGS')) }
  end

  def degraded
    redis { |conn| conn.get(key('DEGRADED')) }
  end

  def degrade!(reason)
    redis { |conn| conn.set(key('DEGRADED'), "#{@clock.call.utc.iso8601} #{reason}", ex: DEGRADED_TTL) }
  end

  def clear_degraded!
    redis { |conn| conn.del(key('DEGRADED')) }
  end

  # An answer of the API that took longer than slow_seconds; SLOW_STREAK in a row degrade the pace.
  def answered_in(seconds)
    @slow_streak = seconds > @slow_seconds ? @slow_streak + 1 : 0
    degrade!("#{SLOW_STREAK} respostas acima de #{@slow_seconds.to_i} s") if @slow_streak >= SLOW_STREAK
  end

  # Calls taken in each window now (counts only), for the rake task.
  def status
    now = @clock.call.to_f
    used = WINDOWS.keys.index_with { |limit| redis { |conn| conn.zcount(key(limit), now - WINDOWS[limit], now) } }
    used[:download_per_minute] = redis { |conn| conn.zcount(key(:download_per_minute), now - 60, now) }
    { chave: name, limites: limits, usados: used, degradado: degraded }
  end

  private

  def stop_if_degraded!
    reason = @stop_when_degraded && degraded
    return unless reason

    raise InboxHistoryImport::SourceSlow,
          "a exportação ficou lenta ou deu erro (#{reason}): este número para e só um segue, a #{DEGRADED_PER_MINUTE} por minuto"
  end

  # Sliding windows of every limit of the bucket. The slot is taken first and given back when a window is
  # over its limit, so two processes at the edge never pass the limit together (one of them waits more).
  def acquire(bucket)
    windows = windows_of(bucket)
    now = @clock.call.to_f
    member = "#{now}-#{SecureRandom.hex(4)}"
    redis do |conn|
      waits = windows.map do |limit, (window, allowed)|
        slot = key(limit)
        conn.zremrangebyscore(slot, '-inf', now - window)
        conn.zadd(slot, now, member)
        conn.expire(slot, window + 60)
        window_wait(conn, slot, window, allowed, now)
      end
      wait = waits.max
      windows.each_key { |limit| conn.zrem(key(limit), member) } if wait.positive?
      wait
    end
  end

  def windows_of(bucket)
    current = limits
    return { download_per_minute: [60, current[:download_per_minute]] } if bucket == :download && current[:download_per_minute]

    WINDOWS.keys.filter_map { |limit| [limit, [WINDOWS[limit], current[limit]]] if current[limit] }.to_h
  end

  # The slot just taken counts: over the limit, wait until the oldest call that keeps it full leaves.
  def window_wait(conn, slot, window, allowed, now)
    count = conn.zcard(slot)
    return 0 if count <= allowed

    _member, score = conn.zrange(slot, count - 1 - allowed, count - 1 - allowed, with_scores: true).first
    (score.to_f + window - now).ceil(2)
  end

  def capped(limit, value)
    return if value.nil?

    number = value.to_i
    return DEFAULTS[limit] unless number.positive?

    [number, CEILINGS[limit]].min
  end

  def key(part)
    "INBOX_HISTORY_IMPORT::PACE::#{name}::#{part.to_s.upcase}"
  end

  def redis(&)
    Redis::Alfred.with(&)
  end
end
