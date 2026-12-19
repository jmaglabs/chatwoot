# Remembers, for each inbox, the content of the webhooks accepted with a valid signature (JMAG Labs fork).
# When two Meta apps are subscribed to the same WhatsApp account, both send every event to the same URL, and
# only the app of the inbox signs with the secret we know. The copy of the other app is recognized here and
# acknowledged without being processed, so Meta stops sending it again.
#
# Only a digest is kept, in Redis and with an expiry. If Redis fails or loses it, the copy is just refused again.
class Whatsapp::AcceptedWebhookRegistry
  # Meta repeats a refused webhook for up to 7 days.
  TTL = 7.days

  # part: Whatsapp::UnifiedWebhookRouter::Part, whose signature the caller has already checked.
  def remember(part)
    Redis::Alfred.set(key(part), 1, ex: TTL.to_i)
  rescue Redis::BaseError => e
    Rails.logger.warn("[WHATSAPP_ACCEPTED_WEBHOOK] could not write (#{e.class.name})")
  end

  def accepted?(part)
    Redis::Alfred.exists?(key(part))
  rescue Redis::BaseError => e
    Rails.logger.warn("[WHATSAPP_ACCEPTED_WEBHOOK] could not read (#{e.class.name})")
    false
  end

  private

  def key(part)
    format(Redis::Alfred::WHATSAPP_ACCEPTED_WEBHOOK, channel_id: part.channel.id, digest: Digest::SHA256.hexdigest(part.payload.to_json))
  end
end
