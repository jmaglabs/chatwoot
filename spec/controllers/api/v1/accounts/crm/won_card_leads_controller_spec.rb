require 'rails_helper'

RSpec.describe 'Leads with a won card API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/won_card_leads" }
  let(:mark) { create(:crm_lead_mark, account: account) }

  def won_card(contact)
    create(:crm_task, funnel: funnel, stage: funnel.stages.won.first, contact: contact)
  end

  before do
    won_card(mark.contact)
    won_card(create(:contact, account: account))
    lost = create(:crm_lead_mark, account: account)
    lost.change_status!('lost', lost_reason: 'price')
    won_card(lost.contact)
  end

  it 'counts first and converts only the open leads when the administrator asks' do
    get path, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body).to eq('count' => 1)
    expect(mark.reload.status).to eq('new')

    perform_enqueued_jobs(only: Crm::Leads::ConvertWonCardLeadsJob) { post path, headers: admin.create_new_auth_token, as: :json }
    expect(response).to have_http_status(:accepted)
    expect(mark.reload).to have_attributes(status: 'customer', status_changed_by_id: admin.id, status_task_id: be_present)
    expect(CrmLeadMark.where(status: 'customer').count).to eq(1)
  end

  it 'is only for administrators' do
    headers = create(:user, account: account, role: :agent).create_new_auth_token
    get path, headers: headers, as: :json
    expect(response).to have_http_status(:unauthorized)
    post path, headers: headers, as: :json
    expect(response).to have_http_status(:unauthorized)
  end
end
