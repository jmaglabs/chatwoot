require 'rails_helper'

RSpec.describe Social::Publishing::Start do
  let(:account) { create(:account) }
  let(:instagram) { create(:channel_instagram, account: account, auth_type: 'unified_login', instagram_id: 'ig-1', expires_at: nil).inbox }
  let(:other) { create(:channel_instagram, account: account, auth_type: 'unified_login', instagram_id: 'ig-2', expires_at: nil).inbox }
  let(:publication) do
    create(:social_publication, account: account, status: 'scheduled', scheduled_at: 1.minute.ago, inboxes: [instagram, other],
                                media: [create(:social_media_file, account: account)])
  end
  let(:start) { described_class.new(publication) }

  it 'starts what is due only once' do
    expect { 2.times { described_class.new(SocialPublication.find(publication.id)).due } }.to have_enqueued_job(Social::PublishTargetJob).twice
    expect(publication.reload).to be_publishing
  end

  it 'leaves alone what is not due, or not scheduled any more' do
    publication.update!(scheduled_at: 1.minute.from_now)
    start.due
    publication.update!(status: 'draft', scheduled_at: 1.minute.ago)
    start.due
    expect(Social::PublishTargetJob).not_to have_been_enqueued
  end

  it 'does not send by surprise what missed its time by far' do
    publication.update!(scheduled_at: 13.hours.ago)

    expect { start.due }.to have_enqueued_mail(AdministratorNotifications::SocialMailer, :publication_failed).once
    expect(publication.reload).to be_failed
    expect(publication.targets.map(&:error_kind)).to eq(%w[late late])
    expect(Social::PublishTargetJob).not_to have_been_enqueued
  end

  it 'fails what has no network any more' do
    publication.targets.destroy_all
    described_class.new(publication.reload).due
    expect(publication.reload).to be_failed
  end

  describe 'again' do
    let(:first) { publication.targets.first }
    let(:last) { publication.targets.last }

    before { publication.failed! }

    it 'sends only the networks that failed, from the start' do
      first.published!
      last.update!(status: 'failed', error_kind: 'temporary', container_id: 'c1', attempts: 3, step: 'processing')

      start.again

      expect(Social::PublishTargetJob).to have_been_enqueued.once.with(last)
      expect(last.reload).to have_attributes(status: 'publishing', container_id: nil, attempts: 0, step: nil, error_kind: nil)
      expect(first.reload).to be_published
    end

    it 'does not send an uncertain one unless the person says so' do
      first.published!
      last.unconfirmed!
      start.again
      start.again(target_id: first.id)
      expect(publication.reload).to be_failed
      expect(Social::PublishTargetJob).not_to have_been_enqueued

      start.again(target_id: last.id)
      expect(Social::PublishTargetJob).to have_been_enqueued.once.with(last)
    end
  end
end
