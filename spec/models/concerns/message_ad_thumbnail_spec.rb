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

  it 'counts the click on the ads page only for customer messages with the ad id' do
    expect { create(:message, message_type: :incoming, content_attributes: { referral: referral.merge(source_id: '700') }) }
      .to have_enqueued_job(Crm::Ads::TrackJob)
    expect do
      create(:message, message_type: :incoming, content_attributes: { referral: referral })
      create(:message, message_type: :outgoing, content_attributes: { referral: referral.merge(source_id: '700') })
    end.not_to have_enqueued_job(Crm::Ads::TrackJob)
  end

  it 'copies the image, or the thumbnail of a video' do
    message = build(:message, content_attributes: { referral: referral.merge(thumbnail_url: 'https://cdn.example.com/thumb.jpg') })
    video = build(:message, content_attributes: { referral: { media_type: 'video', thumbnail_url: 'https://cdn.example.com/thumb.jpg' } })

    expect(message.ad_thumbnail_source_url).to eq('https://cdn.example.com/anuncio.jpg')
    expect(video.ad_thumbnail_source_url).to eq('https://cdn.example.com/thumb.jpg')
  end

  describe 'repeated ad' do
    let(:conversation) { create(:conversation) }

    def receive(referral)
      create(:message, conversation: conversation, account: conversation.account, inbox: conversation.inbox,
                       message_type: :incoming, content_attributes: { referral: referral })
    end

    it 'keeps the card only on the message of the click' do
      first = receive(source_id: '900', ctwa_clid: 'clique-1')
      again = receive(source_id: '900', ctwa_clid: 'clique-1')
      new_click = receive(source_id: '900', ctwa_clid: 'clique-2')

      expect(first.reload.ad_referral).to include('ctwa_clid' => 'clique-1')
      expect(again.reload.ad_referral).to be_nil
      expect(new_click.reload.ad_referral).to include('ctwa_clid' => 'clique-2')
    end

    it 'uses the ad id when there is no click id, only in the same conversation' do
      receive(source_id: '901')
      again = receive(source_id: '901')
      elsewhere = create(:message, message_type: :incoming, content_attributes: { referral: { source_id: '901' } })

      expect(again.reload.ad_referral).to be_nil
      expect(elsewhere.reload.ad_referral).to include('source_id' => '901')
    end
  end
end
