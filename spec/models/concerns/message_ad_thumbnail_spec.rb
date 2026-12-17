require 'rails_helper'

RSpec.describe MessageAdThumbnail do
  let(:referral) { { source_type: 'ad', image_url: 'https://cdn.example.com/anuncio.jpg' } }

  it 'asks for the copy of the picture of an ad answered by the customer' do
    expect { create(:message, message_type: :incoming, content_attributes: { referral: referral }) }
      .to have_enqueued_job(Messages::AdThumbnailJob)
  end

  it 'does not ask for it without an ad, from an agent or without a safe link' do
    expect do
      create(:message, message_type: :incoming)
      create(:message, message_type: :outgoing, content_attributes: { referral: referral })
      create(:message, message_type: :incoming, content_attributes: { referral: { source_type: 'ad', image_url: 'http://cdn.example.com/a.jpg' } })
    end.not_to have_enqueued_job(Messages::AdThumbnailJob)
  end

  it 'prefers the thumbnail, which videos also have' do
    message = build(:message, content_attributes: { referral: referral.merge(thumbnail_url: 'https://cdn.example.com/thumb.jpg') })

    expect(message.ad_thumbnail_source_url).to eq('https://cdn.example.com/thumb.jpg')
  end
end
