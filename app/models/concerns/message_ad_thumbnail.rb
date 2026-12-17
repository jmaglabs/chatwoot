# Copy of the picture of the Click to WhatsApp ad behind a message. The links
# that Meta sends in the referral stop working after some time, so the picture
# is downloaded once (Messages::AdThumbnailJob) and its address is kept in the
# referral as `stored_thumbnail_url`, which the conversation shows first.
module MessageAdThumbnail
  extend ActiveSupport::Concern

  included do
    has_one_attached :ad_thumbnail
    after_create_commit :enqueue_ad_thumbnail_download
  end

  # The `referral` of the content attributes, or nil.
  def ad_referral
    referral = content_attributes&.dig('referral')
    referral.is_a?(Hash) && referral.present? ? referral : nil
  end

  # Picture to copy: the thumbnail (videos only have this one) or the image.
  def ad_thumbnail_source_url
    referral = ad_referral
    return if referral.nil? || referral['stored_thumbnail_url'].present?

    referral.values_at('thumbnail_url', 'image_url').find { |url| url.is_a?(String) && url.match?(%r{\Ahttps://}i) }
  end

  def store_ad_thumbnail_url!
    url = Rails.application.routes.url_helpers.url_for(ad_thumbnail)
    update!(content_attributes: content_attributes.merge('referral' => ad_referral.merge('stored_thumbnail_url' => url)))
  end

  private

  def enqueue_ad_thumbnail_download
    return unless incoming? && ad_thumbnail_source_url

    Messages::AdThumbnailJob.perform_later(self)
  end
end
