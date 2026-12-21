# == Schema Information
#
# Table name: crm_ads
#
#  id                   :bigint           not null, primary key
#  body                 :text
#  clicks_count         :integer          default(0), not null
#  first_seen_at        :datetime         not null
#  headline             :string(255)
#  image_url            :text
#  last_seen_at         :datetime         not null
#  media_type           :string(20)
#  platform             :string(20)
#  source_type          :string(20)
#  source_url           :text
#  thumbnail_url        :text
#  created_at           :datetime         not null
#  updated_at           :datetime         not null
#  account_id           :bigint           not null
#  external_campaign_id :string(64)
#  source_id            :string(255)      not null
#
# Indexes
#
#  index_crm_ads_on_account_id_and_last_seen_at  (account_id,last_seen_at)
#  index_crm_ads_on_account_id_and_source_id     (account_id,source_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#
# An ad (or post) of Meta, or an ad of Google with a tracked link (CrmAdLink),
# that brought conversations to the account, by its id (`source_id` of the
# referral). Rows are created by Crm::Ads::Tracker when a message with a
# referral arrives; nobody creates them by hand.
class CrmAd < ApplicationRecord
  PLATFORM_HOSTS = {
    'instagram' => %w[instagram.com instagr.am ig.me],
    'facebook' => %w[facebook.com fb.com fb.me fb.watch m.me]
  }.freeze

  belongs_to :account
  has_many :clicks, class_name: 'CrmAdClick', foreign_key: :ad_id, dependent: :delete_all, inverse_of: :ad

  # Network of the ad, from the host of its link; nil when unknown.
  def self.platform_for(url)
    host = URI.parse(url.to_s).host.to_s.downcase
    PLATFORM_HOSTS.find { |_platform, hosts| hosts.any? { |known| host == known || host.end_with?(".#{known}") } }&.first
  rescue URI::InvalidURIError
    nil
  end

  # The kept copy of the picture first: the Meta links expire.
  def picture_url
    thumbnail_url.presence || image_url
  end
end
