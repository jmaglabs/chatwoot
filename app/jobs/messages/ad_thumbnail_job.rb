# Downloads the picture of the Click to WhatsApp ad of a message and keeps a
# copy (see MessageAdThumbnail). Failures are only logged: the conversation then
# shows the Meta link while it works, and an empty picture after that.
class Messages::AdThumbnailJob < ApplicationJob
  queue_as :low

  MAX_BYTES = 5.megabytes

  def perform(message)
    url = message.ad_thumbnail_source_url
    return if url.blank? || message.ad_thumbnail.attached?

    SafeFetch.fetch(url, max_bytes: MAX_BYTES, allowed_content_type_prefixes: ['image/']) do |result|
      message.ad_thumbnail.attach(io: result.tempfile, filename: "anuncio-#{message.id}", content_type: result.content_type)
    end
    message.store_ad_thumbnail_url!
    Crm::Ads::Tracker.store_thumbnail(message)
  rescue SafeFetch::Error => e
    Rails.logger.info("[AdThumbnail] message #{message.id}: #{e.class.name}")
  end
end
