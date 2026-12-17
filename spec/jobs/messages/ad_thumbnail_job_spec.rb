require 'rails_helper'

RSpec.describe Messages::AdThumbnailJob do
  let(:picture_url) { 'https://cdn.example.com/anuncio.jpg' }
  let(:message) do
    create(:message, message_type: :incoming,
                     content_attributes: { referral: { source_type: 'ad', headline: 'Promoção de teste', thumbnail_url: picture_url } })
  end

  before do
    allow(Resolv).to receive(:getaddresses).and_call_original
    allow(Resolv).to receive(:getaddresses).with('cdn.example.com').and_return(['93.184.216.34'])
  end

  it 'keeps a copy of the ad picture and its address in the referral' do
    stub_request(:get, picture_url).to_return(status: 200, body: 'fake-image', headers: { 'Content-Type' => 'image/jpeg' })

    described_class.perform_now(message)
    message.reload

    expect(message.ad_thumbnail).to be_attached
    expect(message.content_attributes['referral']['stored_thumbnail_url']).to be_present
    expect(message.content_attributes['referral']['headline']).to eq('Promoção de teste')
    expect(message.ad_thumbnail_source_url).to be_nil
  end

  it 'leaves the message as it is when the picture cannot be downloaded' do
    stub_request(:get, picture_url).to_return(status: 404)

    expect { described_class.perform_now(message) }.not_to raise_error
    expect(message.reload.ad_thumbnail).not_to be_attached
    expect(message.content_attributes['referral']).not_to have_key('stored_thumbnail_url')
  end

  it 'refuses what is not a picture' do
    stub_request(:get, picture_url).to_return(status: 200, body: '<html></html>', headers: { 'Content-Type' => 'text/html' })

    described_class.perform_now(message)

    expect(message.reload.ad_thumbnail).not_to be_attached
  end
end
