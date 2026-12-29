require 'rails_helper'

RSpec.describe GoogleBusiness::ProfileSelection, :google_ads, :google_business do
  let(:connection) { create(:google_business_connection, :connected) }
  let(:selection) { described_class.new(connection) }
  let(:accounts_url) { GoogleBusinessHelpers::ACCOUNTS }
  let(:locations_url) { "#{GoogleBusinessHelpers::LOCATIONS}/accounts/1/locations" }

  before do
    google_app
    stub_google_token
  end

  def refusal_of
    yield
    nil
  rescue GoogleBusiness::Error => e
    e.reason
  end

  describe '#available' do
    it 'reads every page of accounts and of locations, with the fields Google asks for' do
      stub_request(:get,
                   accounts_url).with(query: { pageSize: 20 }).to_return(body: { accounts: [{ name: 'accounts/1' }], nextPageToken: 'a2' }.to_json)
      stub_request(:get, accounts_url).with(query: { pageSize: 20, pageToken: 'a2' }).to_return(body: { accounts: [{ name: 'accounts/2' }] }.to_json)
      fields = { pageSize: 100, readMask: 'name,title,storefrontAddress,metadata' }
      stub_request(:get, locations_url).with(query: fields).to_return(body: { locations: [google_location('10')], nextPageToken: 'l2' }.to_json)
      stub_request(:get, locations_url).with(query: { **fields, pageToken: 'l2' }).to_return(body: { locations: [google_location('11')] }.to_json)
      stub_request(:get, "#{GoogleBusinessHelpers::LOCATIONS}/accounts/2/locations").with(query: fields).to_return(body: '{}')

      expect(selection.available.pluck(:location_name)).to eq(%w[locations/10 locations/11])
      expect(a_request(:get, accounts_url).with(query: { pageSize: 20 },
                                                headers: { 'Authorization' => 'Bearer fake-access-token' })).to have_been_made
    end

    it 'shows the address, what is verified, what is chosen and what another account uses' do
      create(:google_business_profile, google_business_connection: connection, location_name: 'locations/10')
      create(:google_business_profile, location_name: 'locations/11')
      address = { addressLines: ['Rua A, 1', 'Loja 2'], locality: 'São Paulo', administrativeArea: 'SP', postalCode: '01000-000' }
      stub_google_business('accounts/1' => [google_location('10', storefrontAddress: address), google_location('11', metadata: {})],
                           'accounts/2' => [google_location('10')])

      expect(selection.available).to eq(
        [{ google_account_name: 'accounts/1', location_name: 'locations/10', title: 'Loja 10', address: 'Rua A, 1, Loja 2, São Paulo, SP',
           verified: true, chosen: true, taken: false },
         { google_account_name: 'accounts/1', location_name: 'locations/11', title: 'Loja 11', address: nil,
           verified: false, chosen: false, taken: true }]
      )
    end

    it 'is empty when the Google account has no profile' do
      stub_google_business({})
      expect(selection.available).to eq([])

      stub_google_business('accounts/1' => [])
      expect(described_class.new(connection).available).to eq([])
    end

    it 'keeps the profiles of the other groups when Google refuses one, and says so when nothing is left' do
      stub_google_business('accounts/1' => [], 'accounts/2' => [google_location('20')])
      stub_request(:get, locations_url).with(query: hash_including({})).to_return(status: 403, body: google_business_refusal)
      expect(selection.available.pluck(:location_name)).to eq(['locations/20'])

      stub_google_business('accounts/2' => [])
      stub_request(:get, accounts_url).with(query: hash_including({})).to_return(body: { accounts: [{ name: 'accounts/1' }] }.to_json)
      expect(refusal_of { described_class.new(connection).available }).to eq(:access_denied)
    end

    it 'says what is wrong for each answer of Google' do
      accounts = stub_request(:get, accounts_url).with(query: hash_including({}))
      {
        [429, google_business_refusal(status: 'RESOURCE_EXHAUSTED', reason: 'RATE_LIMIT_EXCEEDED', quota_limit_value: '0')] => :project_not_approved,
        [429, google_business_refusal(status: 'RESOURCE_EXHAUSTED', reason: 'RATE_LIMIT_EXCEEDED', quota_limit_value: '300')] => :limit,
        [429, 'not json'] => :limit,
        [403, google_business_refusal(reason: 'SERVICE_DISABLED')] => :api_disabled,
        [403, google_business_refusal(reason: 'ACCESS_TOKEN_SCOPE_INSUFFICIENT')] => :permission_missing,
        [403, google_business_refusal] => :access_denied,
        [401, '{}'] => :token_refused,
        [500, '{}'] => :unreachable
      }.each do |(status, body), reason|
        accounts.to_return(status: status, body: body)
        expect(refusal_of { described_class.new(connection).available }).to eq(reason)
      end

      accounts.to_timeout
      expect(refusal_of { described_class.new(connection).available }).to eq(:unreachable)
    end

    it 'names the API that is not enabled' do
      stub_google_business('accounts/1' => [])
      stub_request(:get, locations_url).with(query: hash_including({}))
                                       .to_return(status: 403, body: google_business_refusal(reason: 'SERVICE_DISABLED'))

      expect { selection.available }.to raise_error(GoogleBusiness::Error, /My Business Business Information API/)
    end

    it 'says when Google does not take the app of the installation' do
      stub_google_token(status: 401, body: { error: 'invalid_client' })
      expect(refusal_of { selection.available }).to eq(:oauth_app_refused)
    end

    it 'stops before the server gives up on the request' do
      stub_google_business('accounts/1' => [google_location('10')])
      stub_request(:get, accounts_url).with(query: hash_including({})).to_return do
        travel 10.seconds
        { body: { accounts: [{ name: 'accounts/1' }] }.to_json }
      end

      expect(refusal_of { selection.available }).to eq(:too_slow)
    end
  end

  describe '#save' do
    before { stub_google_business('accounts/1' => [google_location('10'), google_location('11')], 'accounts/2' => [google_location('20')]) }

    it 'keeps the account of Google that has each profile and leaves the ones that were not chosen' do
      kept = create(:google_business_profile, google_business_connection: connection, location_name: 'locations/10', title: 'Nome antigo')
      create(:google_business_profile, google_business_connection: connection, location_name: 'locations/11')

      selection.save(%w[locations/10 locations/20 locations/20])

      expect(connection.profiles.order(:location_name).pluck(:location_name, :google_account_name, :title, :account_id)).to eq(
        [['locations/10', 'accounts/1', 'Loja 10', connection.account_id], ['locations/20', 'accounts/2', 'Loja 20', connection.account_id]]
      )
      expect(kept.reload.title).to eq('Loja 10')
    end

    it 'refuses a profile the login does not reach or another account uses, and changes nothing' do
      chosen = create(:google_business_profile, google_business_connection: connection, location_name: 'locations/10')
      other = create(:google_business_profile, location_name: 'locations/11', title: 'Loja da outra conta')

      expect(refusal_of { selection.save(%w[locations/20 locations/99]) }).to eq(:profile_unknown)
      expect { selection.save(%w[locations/20 locations/11]) }.to raise_error(GoogleBusiness::Error, /Loja 11|Loja da outra conta/)

      expect(connection.profiles.reload).to eq([chosen])
      expect(other.reload.account_id).not_to eq(connection.account_id)
    end

    it 'refuses a profile that another account takes at the same moment' do
      create(:google_business_profile, location_name: 'locations/10')
      create(:google_business_profile, location_name: 'locations/20', title: 'Loja de antes')
      taken = GoogleBusinessProfile.where(location_name: 'locations/20')
      allow(selection).to receive(:in_other_accounts).and_return(GoogleBusinessProfile.none, taken)

      expect { selection.save(%w[locations/20 locations/11]) }.to raise_error(GoogleBusiness::Error) { |error|
        expect(error.reason).to eq(:profile_taken)
        expect(error.message).to include('Loja de antes')
        expect(error.message).not_to include('Loja 11')
      }
      expect(connection.profiles.reload).to be_empty
    end

    it 'asks to try again when two accounts got in the way of each other and no profile is taken' do
      allow(selection).to receive(:use).and_raise(ActiveRecord::Deadlocked)

      expect(refusal_of { selection.save(['locations/10']) }).to eq(:busy)
    end

    it 'writes always in the same order' do
      written = []
      allow(selection).to receive(:use) { |profile| written << profile[:location_name] }
      selection.save(%w[locations/20 locations/10 locations/11])

      expect(written).to eq(%w[locations/10 locations/11 locations/20])
    end

    it 'saves nothing when somebody disconnected while Google was answering' do
      selection.available
      GoogleBusinessConnection.find(connection.id).disconnect!

      expect(refusal_of { selection.save(['locations/10']) }).to eq(:token_required)
      expect(GoogleBusinessProfile.count).to eq(0)
    end

    it 'leaves every profile without asking Google' do
      create(:google_business_profile, google_business_connection: connection)
      selection.save([])

      expect(connection.profiles.count).to eq(0)
      expect(a_request(:any, /googleapis/)).not_to have_been_made
    end
  end

  describe '#check' do
    let!(:profile) { create(:google_business_profile, google_business_connection: connection, location_name: 'locations/10') }

    before { connection.update!(profiles_checked_at: nil) }

    it 'stops using the profiles that the new login does not reach, and takes them back with a login that does' do
      stub_google_business('accounts/7' => [google_location('99')])
      selection.check

      expect(profile.reload.lost_at).to be_present
      expect(connection.reload).to have_attributes(profiles_to_check?: false, ready?: true)

      stub_google_business('accounts/7' => [google_location('10', title: 'Nome novo')])
      described_class.new(connection).check
      expect(profile.reload).to have_attributes(lost_at: nil, google_account_name: 'accounts/7', title: 'Nome novo')
    end

    it 'decides nothing when Google does not answer' do
      stub_request(:get, accounts_url).with(query: hash_including({})).to_return(status: 500)

      expect(refusal_of { selection.check }).to eq(:unreachable)
      expect(profile.reload.lost_at).to be_nil
      expect(connection.reload).to have_attributes(profiles_to_check?: true, ready?: false)
    end
  end
end
