require 'rails_helper'

RSpec.describe GoogleBusinessConnection do
  let(:connection) { create(:google_business_connection, :connected) }

  it 'never shows the token' do
    expect(connection.as_json.to_s + connection.inspect).not_to include('fake-refresh-token')
  end

  it 'ignores a late refusal of a token that is no longer in use, or of a login that is gone' do
    connection.reconnect!('fake-new-token', nil, connection.slice(:google_account_name).symbolize_keys)

    connection.refuse_token!('fake-refresh-token', 'x')
    expect(connection.reload.token_status).to eq('ok')

    connection.refuse_token!('fake-new-token', 'x')
    expect(connection.reload).to have_attributes(token_status: 'invalid', token_error: 'x')

    described_class.find(connection.id).leave!
    expect(connection.refuse_token!('fake-new-token', 'x')).to be_nil
  end

  describe '.connect!' do
    let(:account) { connection.account }
    let(:same) { connection.slice(:google_account_name, :google_account_title).symbolize_keys }

    it 'adds another Google account without touching the one that is there' do
      before = connection.reload.attributes

      other = described_class.connect!(account, 'fake-token-2', nil, { google_account_name: 'accounts/2', google_account_title: 'Outra' })

      expect(connection.reload.attributes).to eq(before)
      expect(other).to have_attributes(account_id: account.id, refresh_token: 'fake-token-2', google_account_name: 'accounts/2')
    end

    it 'renews the login of the same Google account, whose profiles go on being used' do
      create(:google_business_profile, google_business_connection: connection)
      connection.update!(token_status: 'invalid', token_error: 'x')

      described_class.connect!(account, 'fake-token-2', nil, same)

      expect(described_class.sole).to have_attributes(id: connection.id, refresh_token: 'fake-token-2', ready?: true, token_error: nil)
    end

    it 'does not mix the logins of two accounts, nor the ones Google did not name' do
      described_class.connect!(create(:account), 'fake-token-2', nil, same)
      described_class.connect!(account, 'fake-token-3', nil, {})
      described_class.connect!(account, 'fake-token-4', nil, {})

      expect(described_class.count).to eq(4)
      expect(connection.reload.refresh_token).to eq('fake-refresh-token')
    end
  end

  describe '#reconnect!' do
    before { create(:google_business_profile, google_business_connection: connection) }

    it 'refuses another Google account and changes nothing' do
      expect(connection.reconnect!('fake-token-2', nil, { google_account_name: 'accounts/2' })).to eq('other_account')
      expect(connection.reload).to have_attributes(refresh_token: 'fake-refresh-token', ready?: true)
    end

    it 'waits for the profiles to be checked after it takes a login by the profiles it reaches' do
      connection.update!(google_account_name: nil)
      owner = { google_account_name: 'accounts/2' }

      expect(connection.reconnect!('fake-token-2', nil, owner)).to eq('unconfirmed')
      expect(connection.reconnect!('fake-token-2', nil, owner, reached: [])).to eq('profiles_missing')
      expect(connection.reload.refresh_token).to eq('fake-refresh-token')

      expect(connection.reconnect!('fake-token-2', nil, owner, reached: connection.profiles.pluck(:location_name))).to be_nil
      expect(connection.reload).to have_attributes(refresh_token: 'fake-token-2', profiles_to_check?: true, ready?: false)
    end
  end

  it 'leaves only when no profile uses it' do
    profile = create(:google_business_profile, google_business_connection: connection)
    expect(connection.leave!).to be(false)

    profile.delete
    expect(connection.leave!).to be(true)
    expect(described_class.count).to eq(0)
  end

  it 'goes away with the account, together with its profiles' do
    create(:google_business_profile, google_business_connection: connection)

    connection.account.delete

    expect([described_class.count, GoogleBusinessProfile.count]).to eq([0, 0])
  end
end
