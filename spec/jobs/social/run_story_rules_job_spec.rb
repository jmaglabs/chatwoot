require 'rails_helper'

RSpec.describe Social::RunStoryRulesJob do
  it 'runs the rules that are on, and one with a problem does not stop the others' do
    account = create(:account)
    inbox = create(:channel_instagram, account: account, auth_type: 'unified_login', instagram_id: 'ig-1', expires_at: nil).inbox
    file = create(:social_media_file, account: account)
    first, second, off = create_list(:social_story_rule, 3, account: account, file: file, inboxes: [inbox])
    off.update!(active: false)
    ran = []
    allow(Social::Stories::RunRule).to receive(:new) do |rule|
      ran << rule
      instance_double(Social::Stories::RunRule).tap { |run| allow(run).to receive(:perform) { raise 'boom' if rule == first } }
    end

    described_class.perform_now
    expect(ran).to eq([first, second])

    account.suspended!
    expect { described_class.perform_now }.not_to(change(ran, :size))
  end
end
