require 'rails_helper'

RSpec.describe 'Contact blacklist API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:contact) { create(:contact, account: account, name: 'Ana', phone_number: '+5511987654321') }
  let(:url) { "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/blacklist" }

  it 'lets an agent put the contact in, with the reason, and shows it', :aggregate_failures do
    get url, headers: agent.create_new_auth_token, as: :json
    expect(response.parsed_body).to include('blacklisted' => false, 'reason' => nil, 'can_remove' => false)

    expect { post url, params: { reason: ' Pediu por telefone ' }, headers: agent.create_new_auth_token, as: :json }
      .to change { Audited::Audit.where(auditable_type: 'Contact', auditable_id: contact.id, action: 'blacklist_add').count }.by(1)
    expect(response).to have_http_status(:created)
    expect(response.parsed_body).to include('blacklisted' => true, 'reason' => 'Pediu por telefone', 'same_person_as' => nil,
                                            'created_by' => { 'id' => agent.id, 'name' => agent.available_name })

    post url, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
  end

  it 'lets only administrators take the contact out', :aggregate_failures do
    ContactBlacklist.add!(contact)

    delete url, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)

    delete url, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body).to include('blacklisted' => false)
    expect(Audited::Audit.exists?(auditable_type: 'Contact', auditable_id: contact.id, action: 'blacklist_remove')).to be(true)
  end

  it 'refuses a reason that is too long' do
    post url, params: { reason: 'a' * 501 }, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
  end

  it 'tells that the person is in the blacklist by another contact' do
    ContactBlacklist.add!(contact)
    same = create(:contact, account: account, phone_number: '+551187654321')

    get "/api/v1/accounts/#{account.id}/contacts/#{same.id}/blacklist", headers: agent.create_new_auth_token, as: :json

    expect(response.parsed_body).to include('blacklisted' => true, 'same_person_as' => { 'id' => contact.id, 'name' => 'Ana' })
  end

  it 'hides contacts of another account and refuses who is not in this one', :aggregate_failures do
    get "/api/v1/accounts/#{account.id}/contacts/#{create(:contact).id}/blacklist", headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)

    post url, headers: create(:user, account: create(:account)).create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
  end
end
