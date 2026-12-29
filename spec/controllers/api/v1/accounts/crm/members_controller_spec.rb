require 'rails_helper'

RSpec.describe 'CRM funnel members API', type: :request do
  include_context 'with crm funnel users'

  let(:members_path) { "#{crm_path}/funnels/#{funnel.id}/members" }

  it 'lists the members for admins' do
    get members_path, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['payload'].pluck('id')).to eq([member.id])
  end

  it 'replaces the members' do
    put members_path, params: { user_ids: [outsider.id, admin.id] }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(funnel.members.reload).to contain_exactly(outsider, admin)
    told = Audited::Audit.where(auditable_type: 'CrmFunnelMember', user: admin).map { |audit| [audit.action, audit.audited_changes['user_id']] }
    expect(told).to contain_exactly(['destroy', member.id], ['create', outsider.id], ['create', admin.id])
  end

  it 'refuses people from another account' do
    put members_path, params: { user_ids: [other_admin.id] }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['message']).to eq(I18n.t('crm_funnels.errors.member_not_in_account'))
    expect(funnel.members.reload).to eq([member])
  end

  it 'is not allowed for members, non-members, other accounts and anonymous users' do
    put members_path, params: { user_ids: [] }, headers: member.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)

    get members_path, headers: outsider.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)

    get members_path, headers: other_admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)

    get members_path
    expect(response).to have_http_status(:unauthorized)
    expect(funnel.members.reload).to eq([member])
  end
end
