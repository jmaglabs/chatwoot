require 'rails_helper'

RSpec.describe 'LGPD anonymizations API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }

  it 'lists only the anonymizations of the account' do
    mine = LgpdAnonymization.create!(account: account, contact_id: 1, reason: 'Fictício', status: 'done', requested_by: admin)
    LgpdAnonymization.create!(account: create(:account), contact_id: 2, reason: 'Outra conta')

    get "/api/v1/accounts/#{account.id}/lgpd/anonymizations", headers: admin.create_new_auth_token

    expect(response.parsed_body).to include('done_count' => 1)
    expect(response.parsed_body['payload'].pluck('id')).to eq([mine.id])
  end
end
