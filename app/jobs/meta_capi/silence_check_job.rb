# Runs daily (config/schedule.yml). Alerts the admins of an account whose
# Conversions API is on and had events in the last 7 days that should have
# reached Meta, but none did (failed, expired, stuck, or skipped because of
# the token, the terms or the dataset). Events skipped for reasons the account
# cannot fix here (no ad click, no sale value) do not count.
class MetaCapi::SilenceCheckJob < ApplicationJob
  WINDOW = 7.days
  STUCK_GRACE = 1.hour
  CONFIG_SKIPS = %w[no_token consent no_dataset].freeze

  queue_as :low

  def perform
    CrmMetaConnection.where(enabled: true).find_each do |connection|
      check(connection)
    rescue StandardError => e
      Rails.logger.warn("[MetaCapi] silence check failed for account #{connection.account_id} (#{e.class.name})")
    end
  end

  private

  def check(connection)
    return unless MetaCapi::Gate.module_on?(connection.account)

    events = CrmConversionEvent.where(account_id: connection.account_id, created_at: WINDOW.ago..)
    return if events.exists?(status: 'sent')

    missed = missed_count(events)
    return if missed.zero?

    message = MetaCapi::Alert.in_account_locale(connection.account) { I18n.t('meta_capi.alerts.silence.details', count: missed) }
    MetaCapi::Alert.notify(connection, 'silence', message)
  end

  def missed_count(events)
    events.where(status: %w[failed expired])
          .or(events.where(status: CrmConversionEvent::OPEN_STATUSES, updated_at: ...STUCK_GRACE.ago))
          .or(events.where(status: 'skipped', skip_reason: CONFIG_SKIPS))
          .count
  end
end
