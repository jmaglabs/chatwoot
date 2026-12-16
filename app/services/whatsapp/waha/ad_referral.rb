# Click to WhatsApp ad behind a message from WAHA, in the same shape the Cloud
# API uses ("referral"), or nil. WhatsApp sends the ad as `externalAdReply` in
# the contextInfo of the first message. WAHA passes the raw message on in
# `_data.Message` (GOWS) or `_data.message` (NOWEB); the WEBJS engine does not.
class Whatsapp::Waha::AdReferral
  MAX_DEPTH = 4
  MEDIA_TYPES = { '1' => 'image', 'IMAGE' => 'image', '2' => 'video', 'VIDEO' => 'video' }.freeze

  def self.from(payload)
    new(payload).perform
  end

  def initialize(payload)
    data = payload['_data']
    @message = data.is_a?(Hash) ? data['Message'] || data['message'] : nil
  end

  def perform
    ad = find_ad(@message)
    return if ad.nil?

    {
      source_type: text(ad, 'sourceType').presence || 'ad', source_id: text(ad, 'sourceID', 'sourceId'),
      source_url: url(ad, 'sourceURL', 'sourceUrl'), ctwa_clid: text(ad, 'ctwaClid'),
      headline: text(ad, 'title'), body: text(ad, 'body'), media_type: MEDIA_TYPES[ad['mediaType'].to_s],
      image_url: url(ad, 'originalImageURL', 'originalImageUrl'), thumbnail_url: url(ad, 'thumbnailURL', 'thumbnailUrl')
    }.compact_blank
  end

  private

  # The contextInfo belongs to one part of the message (text, image, ...), which
  # can be wrapped (disappearing messages). Quoted messages live inside the
  # contextInfo and are not visited.
  def find_ad(node, depth = 0)
    return unless node.is_a?(Hash) && depth <= MAX_DEPTH

    context = node['contextInfo']
    ad = context['externalAdReply'] if context.is_a?(Hash)
    return ad if ad?(ad)

    node.except('contextInfo').each_value do |child|
      found = find_ad(child, depth + 1)
      return found if found
    end
    nil
  end

  # Plain link previews can use externalAdReply too, without the ad ids.
  def ad?(value)
    value.is_a?(Hash) && text(value, 'sourceID', 'sourceId', 'ctwaClid').present?
  end

  def text(value, *keys)
    found = keys.filter_map { |key| value[key].presence }.first
    found.to_s.truncate(2000) if found.is_a?(String) || found.is_a?(Integer)
  end

  def url(value, *keys)
    link = text(value, *keys)
    link if link&.match?(%r{\Ahttps?://}i)
  end
end
