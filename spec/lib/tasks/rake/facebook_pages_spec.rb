require 'rails_helper'
require 'rake'

RSpec.describe 'facebook_pages:resubscribe' do # rubocop:disable RSpec/DescribeClass
  subject(:task) { Rake::Task['facebook_pages:resubscribe'] }

  before do
    Rails.application.load_tasks unless Rake::Task.task_defined?('facebook_pages:resubscribe')
    stub_request(:post, /subscribed_apps/).to_return_json(body: { success: true })
    task.reenable
  end

  def resubscribe(inbox)
    with_modified_env(INBOX_ID: inbox.id.to_s) { task.invoke }
  end

  it 'subscribes only the page of that inbox again, and tells when Meta refuses' do
    channel = create(:channel_facebook_page)
    page = create(:inbox, channel: channel, account: channel.account)
    allow(Facebook::Messenger::Subscriptions).to receive(:subscribe)

    expect { resubscribe(page) }.to output(/messaging_referrals/).to_stdout
    expect(Facebook::Messenger::Subscriptions).to have_received(:subscribe)
      .once.with(access_token: channel.page_access_token, subscribed_fields: Channel::FacebookPage::SUBSCRIBED_FIELDS)

    allow(Facebook::Messenger::Subscriptions).to receive(:subscribe).and_raise(StandardError, 'refused')
    task.reenable
    expect { resubscribe(page) }.to raise_error('refused')
  end

  it 'does not touch an inbox of another channel' do
    expect { resubscribe(create(:inbox)) }.to raise_error(ActiveRecord::RecordNotFound)
  end
end
