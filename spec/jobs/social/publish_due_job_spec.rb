require 'rails_helper'

RSpec.describe Social::PublishDueJob do
  let(:account) { create(:account) }
  let(:inbox) { create(:channel_instagram, account: account, auth_type: 'unified_login', instagram_id: 'ig-1', expires_at: nil).inbox }

  def publication(**attributes)
    create(:social_publication, account: account, inboxes: [inbox], **attributes)
  end

  it 'starts the posts whose time came' do
    due = publication(status: 'scheduled', scheduled_at: 1.minute.ago)
    later = publication(status: 'scheduled', scheduled_at: 1.minute.from_now)

    described_class.perform_now

    expect(due.reload).to be_publishing
    expect(later.reload).to be_scheduled
  end

  it 'goes on with the ones that were left on the way, unless someone has them' do
    lost, busy, recent = Array.new(3) { publication(status: 'publishing').targets.sole }
    lost.update!(status: 'publishing', next_attempt_at: 2.minutes.ago, locked_until: 1.minute.ago)
    busy.update!(status: 'publishing', next_attempt_at: 2.minutes.ago, locked_until: 1.minute.from_now)
    recent.update!(status: 'publishing', next_attempt_at: 10.seconds.ago)

    described_class.perform_now

    expect(Social::PublishTargetJob).to have_been_enqueued.once.with(lost)
  end

  it 'closes a post whose network left on the way' do
    left = publication(status: 'publishing')
    left.targets.delete_all

    expect { described_class.perform_now }.to have_enqueued_mail(AdministratorNotifications::SocialMailer, :publication_failed)
    expect(left.reload).to be_failed
  end
end
