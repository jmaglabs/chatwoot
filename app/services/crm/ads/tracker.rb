# Records the ad behind an incoming message: creates the ad of the account the
# first time its id (`source_id` of the referral) shows up, keeps its texts
# and picture up to date, and adds one click. A message is counted once, and a
# click repeated in the same conversation (same ctwa_clid or, without it, the
# same ad) is not counted again. A tracked link of Google brings a new code for
# each click.
class Crm::Ads::Tracker
  def self.store_thumbnail(message)
    url = message.ad_referral&.dig('stored_thumbnail_url')
    source_id = message.ad_referral&.dig('source_id').presence
    return if url.blank? || source_id.nil?

    CrmAd.where(account_id: message.account_id, source_id: source_id.to_s)
         .update_all(thumbnail_url: url, updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
  end

  def initialize(message)
    @message = message
    @referral = message.ad_referral || {}
  end

  def perform
    return unless trackable?

    crm_ad = find_or_create_ad
    refresh(crm_ad)
    add_click(crm_ad) unless counted?(crm_ad)
  rescue ActiveRecord::RecordNotUnique
    nil
  end

  private

  def trackable?
    @message.incoming? && source_id.present? && AccountModules.enabled?(@message.account, 'crm_ads')
  end

  def source_id
    @referral['source_id'].presence&.to_s&.truncate(255, omission: '')
  end

  def clicked_at
    @message.created_at || Time.current
  end

  def ctwa_clid
    @referral['ctwa_clid'].presence&.to_s&.truncate(255, omission: '')
  end

  def find_or_create_ad
    CrmAd.create_or_find_by!(account_id: @message.account_id, source_id: source_id) do |ad|
      ad.first_seen_at = clicked_at
      ad.last_seen_at = clicked_at
    end
  end

  # The newest click brings the current texts of the ad.
  def refresh(crm_ad)
    attributes = { first_seen_at: [crm_ad.first_seen_at, clicked_at].min, last_seen_at: [crm_ad.last_seen_at, clicked_at].max }
    attributes.merge!(details) if clicked_at >= crm_ad.last_seen_at || crm_ad.headline.blank?
    stored = @referral['stored_thumbnail_url'].presence
    attributes[:thumbnail_url] = stored if stored
    crm_ad.update!(attributes)
  end

  def details
    {
      source_type: text('source_type', 20), headline: text('headline', 255), body: @referral['body'].presence,
      source_url: link('source_url'), media_type: text('media_type', 20),
      image_url: link('image_url') || link('thumbnail_url'), platform: platform,
      external_campaign_id: text('campaign_id', 64)
    }.compact
  end

  # The tracked links of Google (Crm::Ads::LinkAttribution), the direct and Messenger (Messages::Messenger::AdReferral) say it.
  def platform
    @referral['platform'].presence_in(%w[google instagram facebook]) || CrmAd.platform_for(@referral['source_url'])
  end

  def text(key, limit)
    value = @referral[key]
    value.to_s.squish.truncate(limit) if value.present?
  end

  def link(key)
    value = @referral[key]
    value if value.is_a?(String) && value.match?(%r{\Ahttps?://}i)
  end

  def counted?(crm_ad)
    return true if CrmAdClick.exists?(message_id: @message.id)
    return false if @referral['link_code'].present? # one code, one click

    crm_ad.clicks.where(conversation_id: @message.conversation_id).exists?(ctwa_clid: ctwa_clid)
  end

  def add_click(crm_ad)
    crm_ad.clicks.create!(
      account_id: @message.account_id, message_id: @message.id, conversation_id: @message.conversation_id,
      contact_id: @message.conversation&.contact_id, inbox_id: @message.inbox_id, ctwa_clid: ctwa_clid, clicked_at: clicked_at
    )
  end
end
