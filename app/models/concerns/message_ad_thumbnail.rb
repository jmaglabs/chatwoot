# Copy of the picture of the Click to WhatsApp ad behind a message. The links
# that Meta sends in the referral stop working after some time, so the picture
# is downloaded once (Messages::AdThumbnailJob) and its address is kept in the
# referral as `stored_thumbnail_url`, which the conversation shows first.
# The card belongs to the message of the click: a later message that repeats
# the same click (ctwa_clid) or, without it, the same ad (source_id) in the
# conversation does not keep the referral. A new click shows the card again.
module MessageAdThumbnail
  extend ActiveSupport::Concern

  included do
    has_one_attached :ad_thumbnail
    before_create :drop_repeated_ad_referral
    after_create_commit :enqueue_ad_thumbnail_download
    after_create_commit :enqueue_ad_tracking
  end

  # The `referral` of the content attributes, or nil.
  def ad_referral
    referral = content_attributes&.dig('referral')
    referral.is_a?(Hash) && referral.present? ? referral : nil
  end

  # Picture to copy: the image or, for videos, the thumbnail.
  def ad_thumbnail_source_url
    referral = ad_referral
    return if referral.nil? || referral['stored_thumbnail_url'].present?

    referral.values_at('image_url', 'thumbnail_url').find { |url| url.is_a?(String) && url.match?(%r{\Ahttps://}i) }
  end

  def store_ad_thumbnail_url!
    url = Rails.application.routes.url_helpers.url_for(ad_thumbnail)
    update!(content_attributes: content_attributes.merge('referral' => ad_referral.merge('stored_thumbnail_url' => url)))
  end

  private

  def drop_repeated_ad_referral
    key, value = ad_referral_identity
    return if value.nil? || conversation_id.nil?

    repeated = Message.where(conversation_id: conversation_id)
                      .exists?(["(messages.content_attributes #>> '{}')::jsonb -> 'referral' ->> ? = ?", key, value])
    self.content_attributes = content_attributes.except('referral') if repeated
  end

  def ad_referral_identity
    referral = ad_referral
    # The code of a tracked link counts once (MessageAdLink).
    return if referral.nil? || referral['link_code'].present?

    clid = referral['ctwa_clid'].presence
    clid ? ['ctwa_clid', clid.to_s] : ['source_id', referral['source_id'].presence&.to_s]
  end

  # The ads page (Crm::Ads::Tracker) counts the click by the ad id.
  def enqueue_ad_tracking
    return unless incoming? && ad_referral&.dig('source_id').present?

    Crm::Ads::TrackJob.perform_later(self)
  end

  def enqueue_ad_thumbnail_download
    return unless incoming? && ad_thumbnail_source_url

    Messages::AdThumbnailJob.perform_later(self)
  end
end
