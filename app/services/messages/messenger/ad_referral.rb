# The ad behind a direct or a Messenger message, in the shape of the `referral` that WhatsApp sends, so the card of the
# message, the ads page, the report and the lead rules work the same: the ad the person clicked to write, or the one they
# commented on before the private reply that started the conversation. A link (ig.me, m.me) also brings a referral, without
# ad: it is left out.
# https://developers.facebook.com/docs/instagram-platform/webhooks/examples
# https://developers.facebook.com/docs/messenger-platform/reference/webhook-events/messaging_referrals
class Messages::Messenger::AdReferral
  # click: the `referral` Meta sent, if any. platform: 'instagram' or 'facebook'.
  pattr_initialize [:click!, :conversation!, :platform!]

  # The referral, or nil. One repeated in the conversation is dropped by MessageAdThumbnail.
  def perform
    from_click || from_comment
  end

  private

  def from_click
    return if click.blank? || click[:ad_id].blank?

    ad = click[:ads_context_data].presence || click
    build(click[:ad_id], ad[:ad_title], image_url: ad[:photo_url], thumbnail_url: ad[:video_url], media_type: ('video' if ad[:video_url].present?))
  end

  def from_comment
    comment = InstagramComment.where(conversation_id: conversation.id).where.not(ad_external_id: nil).order(:private_replied_at).last
    build(comment.ad_external_id, comment.ad_title) if comment
  end

  def build(ad_id, title, **media)
    { source_type: 'ad', platform: platform, source_id: ad_id.to_s, headline: title, **media }.compact_blank.stringify_keys
  end
end
