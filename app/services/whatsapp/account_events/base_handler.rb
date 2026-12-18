class Whatsapp::AccountEvents::BaseHandler
  pattr_initialize [:channel!, :value!, :notifier!]

  private

  def sync_health
    Channels::Whatsapp::HealthSyncJob.perform_later(channel)
  end

  def code(raw)
    raw.to_s.strip.truncate(80, omission: '').presence
  end
end
