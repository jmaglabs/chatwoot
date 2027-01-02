require 'rails_helper'

# Made-up profiles: nothing here calls Meta.
RSpec.describe Social::ReadProfilesJob do
  let(:account) { create(:account) }
  let(:instagram) { create(:channel_instagram, account: account, auth_type: 'unified_login', expires_at: nil).inbox }
  let(:page) { create(:channel_facebook_page, account: account, inbox: create(:inbox, account: account)).inbox }

  before { stub_request(:post, %r{graph.facebook.com/.*/subscribed_apps}).to_return_json(body: { success: true }) }

  it 'reads each profile of the social networks of the active accounts, one after the other' do
    instagram
    page
    create(:channel_instagram, account: account)
    create(:inbox, account: account)
    suspended = create(:account, status: :suspended)
    create(:channel_instagram, account: suspended, auth_type: 'unified_login', expires_at: nil)

    freeze_time do
      described_class.perform_now

      expect(Social::ReadProfileJob).to have_been_enqueued.exactly(:twice)
      expect(Social::ReadProfileJob).to have_been_enqueued.with(instagram.id).at(Time.current)
      expect(Social::ReadProfileJob).to have_been_enqueued.with(page.id).at(2.seconds.from_now)
    end
  end

  it 'runs every four hours, outside the maintenance window' do
    entry = Sidekiq::Cron::Support.load_yaml(ERB.new(Rails.root.join('config/schedule.yml').read).result)['social_read_profiles_job']

    expect(entry).to include('class' => described_class.name, 'queue' => 'low')
    expect(Fugit.parse_cron(entry['cron']).hours).to eq([2, 6, 10, 14, 18, 22])
  end

  describe Social::ReadProfileJob do
    let(:reading) { instance_double(Social::ProfileReading, perform: nil) }

    before { allow(Social::ProfileReading).to receive(:new).and_return(reading) }

    it 'reads the profile' do
      described_class.perform_now(instagram.id)

      expect(Social::ProfileReading).to have_received(:new).with(instagram)
      expect(reading).to have_received(:perform)
    end

    it 'leaves alone the inbox that must be connected again' do
      instagram.channel.prompt_reauthorization!

      described_class.perform_now(instagram.id)

      expect(Social::ProfileReading).not_to have_received(:new)
    end

    it 'leaves alone the network that was turned off for the account' do
      page
      account.disable_features!('channel_facebook')

      described_class.perform_now(page.id)

      expect(Social::ProfileReading).not_to have_received(:new)
    end

    it 'leaves alone what is not a profile of the social networks, or is gone' do
      described_class.perform_now(create(:inbox, account: account).id)
      described_class.perform_now(create(:channel_instagram, account: account).inbox.id)
      described_class.perform_now(0)

      expect(Social::ProfileReading).not_to have_received(:new)
    end
  end
end
