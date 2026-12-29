# Writes again the kept links of the ad pictures of an account: they carry the
# address the system had when the picture was copied, and may point to a copy
# that left with its message. Run by hand after the address of the system changes:
#   Crm::Ads::RefreshPictureLinksJob.perform_later(account_id)
# Changes only links; no picture is downloaded, no message is sent or updated on screen.
class Crm::Ads::RefreshPictureLinksJob < ApplicationJob
  queue_as :low

  REFERRAL = "(messages.content_attributes #>> '{}')::jsonb -> 'referral'".freeze

  def perform(account_id)
    CrmAd.where(account_id: account_id).find_each { |crm_ad| refresh(crm_ad) }
  end

  private

  def refresh(crm_ad)
    messages = Message.where(account_id: crm_ad.account_id).where("#{REFERRAL} ->> 'source_id' = ?", crm_ad.source_id)
    latest = messages.joins(:ad_thumbnail_attachment).reorder(id: :desc).first
    return if latest.nil?

    ad_link = link_to(latest)
    crm_ad.update!(thumbnail_url: ad_link) if crm_ad.thumbnail_url != ad_link
    messages.where("#{REFERRAL} ->> 'stored_thumbnail_url' <> ''").with_attached_ad_thumbnail.find_each do |message|
      update_link(message, message.ad_thumbnail.attached? ? link_to(message) : ad_link)
    end
  end

  def link_to(message)
    Rails.application.routes.url_helpers.url_for(message.ad_thumbnail)
  end

  def update_link(message, link)
    return if message.ad_referral['stored_thumbnail_url'] == link

    referral = message.ad_referral.merge('stored_thumbnail_url' => link)
    message.update_columns(content_attributes: message.content_attributes.merge('referral' => referral)) # rubocop:disable Rails/SkipsModelValidations
  end
end
