require 'rails_helper'

RSpec.describe 'Contact lead mark API', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:contact) { create(:contact, account: account) }
  let(:path) { "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/crm_lead" }
  let(:headers) { agent.create_new_auth_token }

  it 'shows a contact that is not a lead' do
    get path, headers: headers, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq('contact_id' => contact.id, 'lead' => false)
  end

  it 'lets an agent mark and unmark' do
    post path, headers: headers, as: :json
    expect(response.parsed_body).to include('lead' => true, 'origin' => 'manual', 'origin_name' => agent.available_name, 'marked_at' => be_present)

    delete path, headers: headers, as: :json
    expect(response.parsed_body).to include('lead' => false, 'unmarked_by_name' => agent.available_name, 'unmarked_at' => be_present)
  end

  it 'requires a user of the account' do
    get path, as: :json
    expect(response).to have_http_status(:unauthorized)

    get path, headers: create(:user, account: create(:account)).create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
  end
end
