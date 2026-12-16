require 'rails_helper'

RSpec.describe Whatsapp::Waha::AdReferral do
  let(:gows_ad) do
    { 'title' => 'Promo de verão', 'body' => 'Fale com a gente', 'mediaType' => 1, 'sourceType' => 'ad', 'sourceID' => '120',
      'sourceURL' => 'https://fb.me/abc', 'ctwaClid' => 'clid-1', 'thumbnailURL' => 'https://example.com/t.jpg',
      'originalImageURL' => 'javascript:alert(1)' }
  end

  def gows(ad_reply)
    { '_data' => { 'Message' => { 'extendedTextMessage' => { 'text' => 'Oi', 'contextInfo' => { 'externalAdReply' => ad_reply } } } } }
  end

  it 'reads the ad from the GOWS engine' do
    expect(described_class.from(gows(gows_ad))).to eq(
      source_type: 'ad', source_id: '120', source_url: 'https://fb.me/abc', ctwa_clid: 'clid-1', headline: 'Promo de verão',
      body: 'Fale com a gente', media_type: 'image', thumbnail_url: 'https://example.com/t.jpg'
    )
  end

  it 'reads the ad from the NOWEB engine, also in disappearing messages' do
    ad = { 'title' => 'Promo', 'sourceId' => '120', 'sourceUrl' => 'https://fb.me/abc', 'mediaType' => 'VIDEO' }
    inner = { 'imageMessage' => { 'contextInfo' => { 'externalAdReply' => ad } } }
    payload = { '_data' => { 'message' => { 'ephemeralMessage' => { 'message' => inner } } } }

    expect(described_class.from(payload)).to include(source_id: '120', source_type: 'ad', media_type: 'video')
  end

  it 'ignores link previews, quoted ads and messages without raw data' do
    context = { 'quotedMessage' => gows(gows_ad)['_data']['Message'] }
    quoted = { '_data' => { 'Message' => { 'extendedTextMessage' => { 'contextInfo' => context } } } }

    expect(described_class.from(gows({ 'title' => 'Site', 'sourceURL' => 'https://example.com' }))).to be_nil
    expect(described_class.from(quoted)).to be_nil
    expect(described_class.from({ '_data' => { 'notifyName' => 'Maria' } })).to be_nil
    expect(described_class.from({})).to be_nil
  end
end
