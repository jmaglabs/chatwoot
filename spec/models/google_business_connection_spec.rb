require 'rails_helper'

RSpec.describe GoogleBusinessConnection do
  let(:connection) { create(:google_business_connection, :connected) }

  it 'never shows the token' do
    expect(connection.as_json.to_s + connection.inspect).not_to include('fake-refresh-token')
  end

  it 'ignores a late refusal of a token that is no longer in use' do
    connection.connect!('fake-new-token', nil)

    connection.refuse_token!('fake-refresh-token', 'x')
    expect(connection.reload.token_status).to eq('ok')

    connection.refuse_token!('fake-new-token', 'x')
    expect(connection.reload).to have_attributes(token_status: 'invalid', token_error: 'x')
  end

  it 'keeps the last login when two administrators finish the first one at the same time' do
    account = create(:account)
    late = described_class.for(account)
    described_class.connect!(account, 'fake-token-1', nil)
    allow(described_class).to receive(:for).and_return(late)

    described_class.connect!(account, 'fake-token-2', nil)

    expect(described_class.find_by!(account_id: account.id).refresh_token).to eq('fake-token-2')
  end

  it 'goes away with the account, together with its profiles' do
    create(:google_business_profile, google_business_connection: connection)

    connection.account.delete

    expect([described_class.count, GoogleBusinessProfile.count]).to eq([0, 0])
  end
end
