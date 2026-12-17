require 'rails_helper'

RSpec.describe 'CRM lead rules API', type: :request do
  include_context 'with crm funnel users'

  let(:path) { "#{crm_path}/lead_rules" }
  let!(:rule) { create(:crm_lead_rule, account: account, name: 'Anúncios') }

  it 'lists the rules of the account' do
    create(:crm_lead_rule)

    get path, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['payload']).to contain_exactly(
      include('id' => rule.id, 'name' => 'Anúncios', 'condition_type' => 'whatsapp_ad', 'active' => true, 'incomplete' => false)
    )
  end

  it 'is refused to agents and to other accounts' do
    get path, headers: member.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)

    get "#{path}/#{create(:crm_lead_rule).id}", headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
  end

  it 'creates a rule, off unless asked' do
    params = { name: 'Entrada', condition_type: 'first_message', keyword: 'orçamento', funnel_id: funnel.id, stage_id: funnel.stages.first.id }

    post path, params: params, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:created)
    expect(response.parsed_body).to include('active' => false, 'keyword' => 'orçamento', 'stage_name' => funnel.stages.first.name)
  end

  it 'creates a rule for any lead source, with inbox and assignee' do
    inbox = create(:channel_api, account: account).inbox
    params = { name: 'Toda fonte', condition_type: 'lead_source', any_lead_source: true, funnel_id: funnel.id,
               stage_id: funnel.stages.second.id, target_inbox_id: inbox.id, assignee_id: admin.id }

    post path, params: params, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:created)
    expect(response.parsed_body).to include('any_lead_source' => true, 'lead_source_id' => nil, 'incomplete' => false,
                                            'target_inbox_id' => inbox.id, 'target_inbox_name' => inbox.name,
                                            'assignee_id' => admin.id, 'assignee_name' => admin.available_name)
  end

  it 'answers with the reason when the rule is not valid' do
    post path, params: { name: 'X', condition_type: 'inbox' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['message']).to include(I18n.t('crm_leads.errors.inbox_required'))
  end

  it 'updates and deletes' do
    patch "#{path}/#{rule.id}", params: { active: false }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['active']).to be false

    delete "#{path}/#{rule.id}", headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    expect(CrmLeadRule.exists?(rule.id)).to be false
  end

  describe 'existing contacts' do
    let(:label) { create(:label, account: account, title: 'vip') }
    let(:label_rule) { create(:crm_lead_rule, account: account, condition_type: 'label', label: label, active: false) }

    before { create(:contact, account: account).add_labels(['vip']) }

    it 'counts without marking anyone' do
      get "#{path}/#{label_rule.id}/existing_contacts", headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to eq('count' => 1)
      expect(CrmLeadMark.count).to eq(0)
    end

    it 'marks them in the background when asked' do
      expect { post "#{path}/#{label_rule.id}/existing_contacts", headers: admin.create_new_auth_token, as: :json }
        .to have_enqueued_job(Crm::Leads::MarkExistingContactsJob).with(label_rule)
      expect(response).to have_http_status(:accepted)
    end

    it 'is refused to agents' do
      post "#{path}/#{label_rule.id}/existing_contacts", headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end
end
