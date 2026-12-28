require 'rails_helper'

RSpec.describe Crm::Ads::Tracker do
  let(:conversation) { create(:conversation) }
  let(:account) { conversation.account }
  let(:referral) do
    { source_type: 'ad', source_id: '120000001', ctwa_clid: 'clique-1', headline: 'Promoção de teste',
      body: 'Texto fictício', source_url: 'https://www.instagram.com/p/exemplo', image_url: 'https://cdn.example.com/a.jpg' }
  end

  def receive(attributes, at: Time.current, target: conversation)
    create(:message, conversation: target, account: target.account, inbox: target.inbox, message_type: :incoming,
                     created_at: at, content_attributes: { referral: attributes })
  end

  def track(message)
    described_class.new(message).perform
  end

  it 'creates the ad the first time its id arrives and counts the click' do
    message = receive(referral)

    expect { track(message) }.to change(CrmAd, :count).by(1).and change(CrmAdClick, :count).by(1)

    ad = CrmAd.last
    expect(ad).to have_attributes(account_id: account.id, source_id: '120000001', platform: 'instagram',
                                  headline: 'Promoção de teste', image_url: 'https://cdn.example.com/a.jpg', clicks_count: 1)
    expect(ad.clicks.last).to have_attributes(message_id: message.id, contact_id: conversation.contact_id, ctwa_clid: 'clique-1')
  end

  it 'takes the platform of an Instagram direct from the referral, which has no link' do
    track(receive(referral.except(:ctwa_clid, :source_url).merge(platform: 'instagram')))

    expect(CrmAd.last).to have_attributes(platform: 'instagram', source_url: nil, clicks_count: 1)
  end

  it 'takes the platform of Messenger from the referral too' do
    track(receive(referral.except(:ctwa_clid, :source_url).merge(platform: 'facebook')))

    expect(CrmAd.last.platform).to eq('facebook')
  end

  it 'counts a message once, and a new click on the same ad as another click' do
    first = receive(referral)
    track(first)
    track(first)
    track(receive(referral.merge(ctwa_clid: 'clique-2')))

    expect(CrmAd.count).to eq(1)
    expect(CrmAd.last.clicks_count).to eq(2)
  end

  it 'does not count the same ad again in the conversation when there is no click id' do
    no_clid = referral.except(:ctwa_clid)
    track(receive(no_clid))
    track(create(:message, conversation: conversation, account: account, inbox: conversation.inbox,
                           message_type: :incoming, content_attributes: { 'text' => 'oi' }))

    other = create(:conversation, account: account)
    track(receive(no_clid, target: other))

    expect(CrmAd.last.clicks_count).to eq(2)
  end

  it 'keeps the newest texts and the first and last dates' do
    old = 3.days.ago.change(usec: 0)
    track(receive(referral.merge(headline: 'Nova chamada')))
    track(receive(referral.merge(ctwa_clid: 'antigo', headline: 'Chamada antiga'), at: old))

    expect(CrmAd.last).to have_attributes(headline: 'Nova chamada', first_seen_at: old)
  end

  it 'ignores messages without the ad id and messages of the team' do
    track(receive(referral.except(:source_id)))
    track(create(:message, conversation: conversation, account: account, inbox: conversation.inbox,
                           message_type: :outgoing, content_attributes: { referral: referral }))

    expect(CrmAd.count).to eq(0)
  end

  it 'keeps the stored copy of the picture' do
    message = receive(referral)
    track(message)
    message.update!(content_attributes: { referral: message.ad_referral.merge('stored_thumbnail_url' => 'https://app.example.com/copia.jpg') })

    described_class.store_thumbnail(message)

    expect(CrmAd.last.picture_url).to eq('https://app.example.com/copia.jpg')
  end
end
