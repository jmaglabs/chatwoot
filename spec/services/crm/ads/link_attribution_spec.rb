require 'rails_helper'

# Made-up link and people: nothing here calls Google or WhatsApp.
RSpec.describe Crm::Ads::LinkAttribution do
  let(:account) { create(:account) }
  let(:link) { create(:crm_ad_link, account: account, name: 'Campanha de inverno') }
  let(:contact) { create(:contact, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: link.inbox, contact: contact) }
  let(:place) { { campaign_id: '7001', ad_group_id: '8001', creative_id: '600100', gclid: 'clique' } }

  def click(**attributes)
    create(:crm_ad_link_click, ad_link: link, **place, **attributes)
  end

  def receive(text, conversation: self.conversation, **)
    create(:message, message_type: :incoming, account: account, inbox: conversation.inbox, conversation: conversation,
                     sender: contact, content: text, **).reload
  end

  it 'gives the message the ad of the code, once' do
    code = click.code
    message = receive("Olá!\n\nRef: #{code.downcase}")

    expect(message.ad_referral).to eq(
      'source_type' => 'ad', 'platform' => 'google', 'source_id' => '600100', 'headline' => 'Campanha de inverno',
      'campaign_id' => '7001', 'ad_group_id' => '8001', 'link_code' => code, 'gclid' => 'clique'
    )
    expect(CrmAdLinkClick.exists?(code: code)).to be(false)
    expect(link.reload.conversations_count).to eq(1)
    expect(receive("Ref: #{code}").ad_referral).to be_nil
  end

  it 'falls back to the campaign and then to the link' do
    expect(receive(click(creative_id: nil).code).ad_referral['source_id']).to eq('campaign-7001')
    expect(receive(click(creative_id: nil, campaign_id: nil).code).ad_referral['source_id']).to eq("link-#{link.id}")
  end

  it 'leaves the message alone without a code that waits for this inbox' do
    elsewhere = create(:conversation, account: account)
    waiting = click.code

    expect(receive('Olá!').ad_referral).to be_nil
    expect(receive('Ref: GABCDEFG').ad_referral).to be_nil
    expect(receive(click(created_at: 31.days.ago).code).ad_referral).to be_nil
    expect(receive(waiting, conversation: elsewhere).ad_referral).to be_nil
    expect(create(:message, message_type: :outgoing, conversation: conversation, inbox: link.inbox, account: account, content: waiting).ad_referral)
      .to be_nil
    expect(CrmAdLinkClick.exists?(code: waiting)).to be(true)
  end

  it 'keeps the ad that WhatsApp says, and nothing while the module is off' do
    code = click.code
    expect(receive(code, content_attributes: { referral: { source_id: '900' } }).ad_referral).to eq('source_id' => '900')
    account.disable_features!('crm_ads')
    expect(receive(code).ad_referral).to be_nil
  end

  it 'counts each click on the ads page and marks the person as a lead of the ad' do
    rule = create(:crm_lead_rule, account: account, condition_type: 'whatsapp_ad')
    messages = [receive(click.code), receive(click.code)]
    messages.each { |message| Crm::Ads::Tracker.new(message).perform }
    Crm::Leads::RuleEngine.new(contact).message_received(messages.first)

    ad = CrmAd.find_by!(account_id: account.id, source_id: '600100')
    expect(ad).to have_attributes(platform: 'google', headline: 'Campanha de inverno', external_campaign_id: '7001', clicks_count: 2)
    expect(CrmLeadMark.find_by(contact: contact).rule_id).to eq(rule.id)
  end

  it 'gives the click id to the person who asks for their data' do
    Crm::Ads::Tracker.new(receive(click.code)).perform

    clicks = DataExports::Person::Records.new(contact, include_internal: false).sections[:ad_clicks]
    expect(clicks.sole).to include(platform: 'google', click_id: 'clique')
  end
end
