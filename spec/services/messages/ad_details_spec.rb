require 'rails_helper'

# Dados de anúncio fictícios: nenhum vem de uma conta real.
RSpec.describe Messages::AdDetails do
  let(:account) { create(:account) }
  let(:whatsapp_channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end
  let(:inbox) { whatsapp_channel.inbox }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:referral) do
    {
      'source_url' => 'https://www.instagram.com/p/TESTE123/', 'source_id' => '120000000000000001', 'source_type' => 'ad',
      'headline' => '[TESTE] Fale pelo Zap', 'body' => "[TESTE] Linha 1\nLinha 2", 'media_type' => 'video',
      'thumbnail_url' => 'https://example.com/thumb.jpg', 'video_url' => 'https://example.com/video.mp4',
      'ctwa_clid' => 'ARTESTE_clid_000'
    }
  end

  def incoming(content_attributes)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                     content_attributes: content_attributes)
  end

  def ad_of(message)
    described_class.new(message.reload).perform
  end

  it 'is nil when the message did not come from an ad' do
    expect(ad_of(incoming({}))).to be_nil
  end

  it 'shows what the referral of Meta says' do
    expect(ad_of(incoming(referral: referral))).to eq(
      platform: 'instagram', kind: 'ad', source_id: '120000000000000001', ctwa_clid: 'ARTESTE_clid_000',
      headline: '[TESTE] Fale pelo Zap', body: "[TESTE] Linha 1\nLinha 2", media_type: 'video',
      picture_url: 'https://example.com/thumb.jpg', video_url: 'https://example.com/video.mp4',
      source_url: 'https://www.instagram.com/p/TESTE123/',
      ad_name: nil, campaign_name: nil, campaign_id: nil, adset_name: nil, adset_id: nil
    )
  end

  it 'adds campaign and ad set already saved by the spend sync, without the spend' do
    create(:crm_ad_spend, account: account, external_ad_id: '120000000000000001', date: 3.days.ago.to_date,
                          campaign_name: '[TESTE] Antiga', ad_name: '[TESTE] Antigo')
    create(:crm_ad_spend, account: account, external_ad_id: '120000000000000001', date: 1.day.ago.to_date,
                          external_campaign_id: '7001', campaign_name: '[TESTE] Campanha', external_adset_id: '8001',
                          adset_name: '[TESTE] Conjunto', ad_name: '[TESTE] Anúncio')

    ad = ad_of(incoming(referral: referral))

    expect(ad).to include(campaign_name: '[TESTE] Campanha', campaign_id: '7001', adset_name: '[TESTE] Conjunto',
                          adset_id: '8001', ad_name: '[TESTE] Anúncio')
    expect(ad.keys).not_to include(:spend)
  end

  it 'does not read the spend of another account' do
    create(:crm_ad_spend, external_ad_id: '120000000000000001', campaign_name: '[TESTE] De outra conta')

    expect(ad_of(incoming(referral: referral))[:campaign_name]).to be_nil
  end

  it 'prefers the copy of the picture kept by Chatwoot and drops links that are not web links' do
    message = incoming(referral: referral.merge('stored_thumbnail_url' => 'https://example.com/guardada.jpg',
                                                'source_url' => 'javascript:alert(1)', 'video_url' => 'data:text/html,x'))

    expect(ad_of(message)).to include(picture_url: 'https://example.com/guardada.jpg', source_url: nil, video_url: nil,
                                      platform: nil)
  end

  it 'falls back to the texts and picture of the saved ad' do
    CrmAd.create!(account: account, source_id: '555', headline: '[TESTE] Salvo', body: '[TESTE] Texto salvo', platform: 'facebook',
                  media_type: 'image', thumbnail_url: 'https://example.com/salva.jpg', source_url: 'https://fb.me/teste',
                  first_seen_at: 1.day.ago, last_seen_at: 1.day.ago)

    ad = ad_of(incoming(referral: { 'source_id' => '555' }))

    expect(ad).to include(platform: 'facebook', kind: 'post', headline: '[TESTE] Salvo', body: '[TESTE] Texto salvo',
                          media_type: 'image', picture_url: 'https://example.com/salva.jpg', source_url: 'https://fb.me/teste')
  end

  it 'takes the platform of an Instagram direct from the referral, which has no link' do
    expect(ad_of(incoming(referral: { 'source_id' => '888', 'platform' => 'instagram', 'source_type' => 'ad' })))
      .to include(platform: 'instagram', kind: 'ad', source_url: nil)
  end

  it 'reads the media type of a Twilio referral and the campaign of a Google tracked link' do
    twilio = incoming(referral: { 'source_id' => '777', 'ctwa_clid' => 'x', 'media_content_type' => 'image/jpeg',
                                  'media_url' => 'https://example.com/twilio.jpg' })
    google = incoming(referral: { 'source_id' => 'g-1', 'platform' => 'google', 'source_type' => 'ad',
                                  'campaign_id' => '9001', 'ad_group_id' => '9101', 'link_code' => 'abc' })

    expect(ad_of(twilio)).to include(kind: 'ad', media_type: 'image', picture_url: 'https://example.com/twilio.jpg')
    expect(ad_of(google)).to include(platform: 'google', campaign_id: '9001', adset_id: '9101')
  end
end
