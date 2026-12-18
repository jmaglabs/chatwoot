# Finds the Google ad behind a message that brings the code of a tracked link
# (CrmAdLink) and gives it in the shape of the `referral` that WhatsApp sends
# for the ads of Meta, so the card, the ads page, the report and the lead rules
# work the same. A code counts once: the click is deleted, in the transaction of
# the message, and its data stays only in the message.
class Crm::Ads::LinkAttribution
  def initialize(message)
    @message = message
  end

  # The referral, or nil.
  def claim
    codes = CrmAdLinkClick.codes_in(@message.content)
    return if codes.empty? || !AccountModules.enabled?(@message.account, 'crm_ads')

    click = find_click(codes)
    return if click.nil? || CrmAdLinkClick.where(id: click.id).delete_all.zero?

    CrmAdLink.update_counters(click.ad_link_id, conversations_count: 1) # rubocop:disable Rails/SkipsModelValidations
    referral(click)
  end

  private

  def find_click(codes)
    links = CrmAdLink.where(account_id: @message.account_id, inbox_id: @message.inbox_id)
    CrmAdLinkClick.waiting.where(code: codes, ad_link_id: links.select(:id)).order(id: :desc).first
  end

  def referral(click)
    {
      'source_type' => 'ad', 'platform' => 'google', 'source_id' => source_id(click), 'headline' => click.ad_link.name,
      'campaign_id' => click.campaign_id, 'ad_group_id' => click.ad_group_id, 'link_code' => click.code,
      **click.slice(*CrmAdLinkClick::CLICK_IDS)
    }.compact
  end

  # The ad, or the campaign when Google did not say the ad (Performance Max), or
  # the link itself when the address came without the suffix.
  def source_id(click)
    return click.creative_id if click.creative_id
    return Crm::AdSpend::GoogleSource.campaign_ad_id(click.campaign_id) if click.campaign_id

    "link-#{click.ad_link_id}"
  end
end
