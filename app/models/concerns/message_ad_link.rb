# A customer message with the code of a tracked link gets the `referral` of the
# Google ad behind it (Crm::Ads::LinkAttribution). Comes before MessageAdThumbnail,
# which counts the click.
module MessageAdLink
  extend ActiveSupport::Concern

  included do
    before_create :attach_ad_link_referral
  end

  private

  def attach_ad_link_referral
    return if !incoming? || content.blank? || content_attributes&.dig('referral').present?

    referral = Crm::Ads::LinkAttribution.new(self).claim
    self.content_attributes = content_attributes.merge('referral' => referral) if referral
  end
end
