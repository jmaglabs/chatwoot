require 'rails_helper'

RSpec.describe 'CRM funnel inboxes API', type: :request do
  include_context 'with crm funnel users'

  let(:inboxes_path) { "#{crm_path}/funnels/#{funnel.id}/inboxes" }
  let(:inbox) { create(:inbox, account: account) }

  it 'links and lists inboxes for admins' do
    put inboxes_path, params: { inbox_ids: [inbox.id] }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['payload'].pluck('id')).to eq([inbox.id])

    get inboxes_path, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['payload'].first).to include('id' => inbox.id, 'name' => inbox.name, 'channel_type' => 'Channel::WebWidget')
  end

  it 'unlinks inboxes' do
    create(:crm_funnel_inbox, funnel: funnel, inbox: inbox)

    put inboxes_path, params: { inbox_ids: [] }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(funnel.inboxes.reload).to be_empty
    expect(Audited::Audit.find_by(auditable_type: 'CrmFunnelInbox', user: admin))
      .to have_attributes(action: 'destroy', audited_changes: { 'funnel_id' => funnel.id, 'inbox_id' => inbox.id })
  end

  it 'refuses inboxes from another account' do
    put inboxes_path, params: { inbox_ids: [create(:inbox).id] }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['message']).to eq(I18n.t('crm_funnels.errors.inbox_not_in_account'))
  end

  it 'is not allowed for members, non-members, other accounts and anonymous users' do
    put inboxes_path, params: { inbox_ids: [inbox.id] }, headers: member.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)

    get inboxes_path, headers: outsider.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)

    get inboxes_path, headers: other_admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)

    get inboxes_path
    expect(response).to have_http_status(:unauthorized)
    expect(funnel.inboxes.reload).to be_empty
  end
end
