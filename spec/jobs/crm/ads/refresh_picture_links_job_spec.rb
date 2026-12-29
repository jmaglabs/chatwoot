require 'rails_helper'

RSpec.describe Crm::Ads::RefreshPictureLinksJob do
  let(:account) { create(:account) }
  let(:conversations) { Array.new(4) { create(:conversation, account: account) } }
  let(:old_link) { 'https://old.example.com/rails/active_storage/blobs/redirect/gone/anuncio-1' }
  let(:crm_ad) { CrmAd.find_by!(account: account, source_id: '5005') }

  def click(conversation, stored: old_link, picture: true, source_id: '5005')
    message = create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation, message_type: :incoming,
                               content_attributes: { referral: { source_type: 'ad', source_id: source_id, stored_thumbnail_url: stored }.compact })
    message.ad_thumbnail.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'a.png', content_type: 'image/png') if picture
    Crm::Ads::Tracker.new(message).perform
    message
  end

  def link_of(message)
    Rails.application.routes.url_helpers.url_for(message.ad_thumbnail)
  end

  before { account.enable_features!('crm_ads') }

  it 'points the messages to their own copy, or to the newest one of the ad, and the ad to the newest' do
    first = click(conversations[0])
    newest = click(conversations[1])
    without_copy = click(conversations[2], picture: false)
    never_kept = click(conversations[3], stored: nil, picture: false)

    2.times { described_class.perform_now(account.id) }

    expect(crm_ad.thumbnail_url).to eq(link_of(newest))
    links = [first, newest, without_copy, never_kept].map { |message| message.reload.ad_referral['stored_thumbnail_url'] }
    expect(links).to eq([link_of(first), link_of(newest), link_of(newest), nil])
  end

  it 'leaves an ad without any copy and the other accounts as they are' do
    lost = click(conversations[0], picture: false)
    other = click(create(:conversation))

    described_class.perform_now(account.id)

    expect(crm_ad.thumbnail_url).to eq(old_link)
    expect([lost, other].map { |message| message.reload.ad_referral['stored_thumbnail_url'] }).to all(eq(old_link))
  end
end
