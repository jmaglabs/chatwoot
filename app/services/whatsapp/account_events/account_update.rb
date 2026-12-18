# account_update: restriction, policy violation, block or disconnection of the WhatsApp account.
# The other events (partner, calling tier...) only refresh the stored health.
class Whatsapp::AccountEvents::AccountUpdate < Whatsapp::AccountEvents::BaseHandler
  VIOLATION_REPEAT = 24.hours
  DISCONNECTED_EVENTS = %w[ACCOUNT_DELETED ACCOUNT_OFFBOARDED PARTNER_REMOVED PARTNER_APP_UNINSTALLED].freeze
  BLOCK_KINDS = { 'DISABLE' => 'account_blocked', 'SCHEDULE_FOR_DISABLE' => 'account_block_planned', 'REINSTATE' => 'account_unblocked' }.freeze

  def perform
    case event
    when 'ACCOUNT_RESTRICTION' then record_restriction
    when 'ACCOUNT_VIOLATION' then record_violation
    when 'DISABLED_UPDATE' then record_block
    when 'ACCOUNT_RECONNECTED' then record_connection(active: false)
    when *DISCONNECTED_EVENTS then record_connection(active: true)
    end
    sync_health
  end

  private

  def event
    @event ||= code(value[:event])
  end

  def record_restriction
    restrictions = Array(value[:restriction_info]).grep(Hash)
    codes = restrictions.filter_map { |item| code(item[:restriction_type]) }.uniq.sort
    ends = restrictions.map { |item| time_from(item[:expiration]) }
    expires_at = ends.max if ends.any? && ends.all?
    notifier.record(subject: 'account:restriction', kind: 'account_restricted', expires_at: expires_at,
                    state: Digest::SHA256.hexdigest([codes, expires_at&.to_i].to_json),
                    data: { restrictions: codes, expires_at: expires_at&.iso8601 })
  end

  def record_violation
    type = code(value.dig(:violation_info, :violation_type)) || 'UNKNOWN'
    notifier.record(subject: "account:violation:#{type}", kind: 'account_violation', state: type, repeat_after: VIOLATION_REPEAT,
                    data: { violation: type.tr('_', ' ') })
  end

  def record_block
    state = code(value.dig(:ban_info, :waba_ban_state))
    return unless BLOCK_KINDS.key?(state)

    notifier.record(subject: 'account:block', kind: BLOCK_KINDS[state], state: state, active: state != 'REINSTATE')
  end

  def record_connection(active:)
    notifier.record(subject: 'account:connection', kind: active ? 'account_disconnected' : 'account_reconnected',
                    state: active ? 'disconnected' : 'connected', active: active)
  end

  def time_from(raw)
    return Time.zone.at(raw.to_i) if raw.to_s.match?(/\A\d+\z/)

    Time.zone.parse(raw.to_s)
  rescue ArgumentError
    nil
  end
end
