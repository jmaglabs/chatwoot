require 'rails_helper'

RSpec.describe Social::Publishing::Settle do
  let(:account) { create(:account) }
  let(:inbox) { create(:channel_instagram, account: account, auth_type: 'unified_login', instagram_id: 'ig-1', expires_at: nil).inbox }
  let(:photo) { create(:social_media_file, account: account) }
  let(:rule) { create(:social_story_rule, account: account, file: photo, inboxes: [inbox]) }

  # nil: it went out.
  def close(error_kind, story_rule: rule)
    story = create(:social_publication, :story, account: account, story_rule: story_rule, inboxes: [inbox], media: [photo], status: 'publishing')
    story.targets.sole.update!(status: error_kind ? 'failed' : 'published', error_kind: error_kind)
    described_class.new(story).perform
  end

  def warn
    have_enqueued_mail(AdministratorNotifications::SocialMailer, :publication_failed)
  end

  it 'tells about an automatic story once while it goes on failing for the same reason' do
    expect { close('permission') }.to warn.once
    expect { 2.times { close('permission') } }.not_to warn
    expect { close('photo_refused') }.to warn.once
    expect { close(nil) }.not_to warn
    expect { close('photo_refused') }.to warn.once
  end

  it 'tells about each rule, and about each story the person made' do
    close('permission')
    expect { close('permission', story_rule: create(:social_story_rule, account: account, file: photo, inboxes: [inbox])) }.to warn.once
    expect { 2.times { close('permission', story_rule: nil) } }.to warn.twice
  end
end
