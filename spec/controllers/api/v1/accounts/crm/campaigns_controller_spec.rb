require 'rails_helper'

RSpec.describe 'CRM funnel campaigns API', type: :request do
  include ActiveJob::TestHelper
  include_context 'with crm funnel users'

  let(:campaigns_path) { "#{crm_path}/campaigns" }
  let(:headers) { admin.create_new_auth_token }
  let!(:campaign) { create(:crm_campaign, account: account, name: 'Retomar leads', created_by: admin, audience: { funnel_id: funnel.id }) }

  def card(stage: funnel.stages.first)
    conversation = create(:conversation, account: account, contact: create(:contact, account: account, name: 'Cliente Teste'))
    create(:crm_task, funnel: funnel, stage: stage, account: account, conversation: conversation, contact: conversation.contact,
                      title: 'Proposta Teste')
  end

  describe 'access' do
    it 'requires a login' do
      get campaigns_path

      expect(response).to have_http_status(:unauthorized)
    end

    it 'refuses agents on every action' do
      requests = [
        [:get, campaigns_path], [:get, "#{campaigns_path}/#{campaign.id}"], [:post, campaigns_path],
        [:patch, "#{campaigns_path}/#{campaign.id}"], [:delete, "#{campaigns_path}/#{campaign.id}"],
        [:post, "#{campaigns_path}/preview"], [:post, "#{campaigns_path}/#{campaign.id}/start"],
        [:post, "#{campaigns_path}/#{campaign.id}/cancel"]
      ]

      requests.each do |verb, path|
        public_send(verb, path, headers: member.create_new_auth_token, params: { name: 'X', audience: { funnel_id: funnel.id } }, as: :json)
        expect(response).to have_http_status(:unauthorized), "#{verb} #{path} returned #{response.status}"
      end
      expect(campaign.reload).to be_draft
    end

    it 'returns 404 for campaigns of another account' do
      other = create(:crm_campaign)

      get "#{campaigns_path}/#{other.id}", headers: headers, as: :json
      expect(response).to have_http_status(:not_found)

      post "#{campaigns_path}/#{other.id}/start", headers: headers, as: :json
      expect(response).to have_http_status(:not_found)
      expect(other.reload).to be_draft
    end
  end

  describe 'GET index' do
    it 'lists the campaigns of the account with their counts' do
      create(:crm_campaign, name: 'Outra conta')

      get campaigns_path, headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      payload = response.parsed_body['payload']
      expect(payload.size).to eq(1)
      expect(payload.first).to include('id' => campaign.id, 'name' => 'Retomar leads', 'kind' => 'message', 'status' => 'draft',
                                       'funnel_name' => funnel.name, 'editable' => true, 'deletable' => true, 'cancellable' => false)
      expect(payload.first['counts']).to include('pending' => 0, 'sent' => 0)
      expect(payload.first['created_by']).to eq('id' => admin.id, 'name' => admin.name)
    end
  end

  describe 'GET show' do
    it 'shows the audience names, the counts and the latest recipients' do
      campaign.update!(audience: { funnel_id: funnel.id, stage_ids: [funnel.stages.first.id] })
      task = card
      create(:crm_campaign_recipient, campaign: campaign, crm_task: task, conversation: task.conversation, status: 'skipped',
                                      error_code: 'contact_opted_out')

      get "#{campaigns_path}/#{campaign.id}", headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body['audience_names']).to include('funnel' => { 'id' => funnel.id, 'name' => funnel.name },
                                                'stages' => [{ 'id' => funnel.stages.first.id, 'name' => 'Novo' }])
      expect(body['counts']).to include('skipped' => 1)
      expect(body['recipients'].first).to include('status' => 'skipped', 'error_code' => 'contact_opted_out',
                                                  'card' => { 'id' => task.id, 'title' => 'Proposta Teste' },
                                                  'contact' => { 'id' => task.contact_id, 'name' => 'Cliente Teste' })
      expect(body['recipients'].first['conversation']).to include('display_id' => task.conversation.display_id)
    end
  end

  describe 'POST create' do
    it 'creates a draft' do
      post campaigns_path, headers: headers, as: :json,
                           params: { name: 'Reativação', kind: 'message', content: 'Oi {{contact.first_name}}!',
                                     audience: { funnel_id: funnel.id, stage_ids: [funnel.stages.last.id] } }

      expect(response).to have_http_status(:created)
      created = CrmCampaign.find(response.parsed_body['id'])
      expect(created).to have_attributes(name: 'Reativação', status: 'draft', created_by: admin, account: account)
      expect(created.audience['stage_ids']).to eq([funnel.stages.last.id])
    end

    it 'creates a flow campaign' do
      flow = create(:crm_followup_flow, account: account)

      post campaigns_path, headers: headers, as: :json,
                           params: { name: 'Fluxo', kind: 'flow', followup_flow_id: flow.id, audience: { funnel_id: funnel.id } }

      expect(response).to have_http_status(:created)
      expect(response.parsed_body['followup_flow']).to include('id' => flow.id, 'active' => false)
    end

    it 'explains what is wrong' do
      post campaigns_path, headers: headers, as: :json, params: { name: '', kind: 'message', content: 'Oi', audience: {} }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq("#{I18n.t('crm_campaigns.errors.name_blank')} #{I18n.t('crm_campaigns.errors.funnel_required')}")
      expect(response.parsed_body['field_errors'].keys).to contain_exactly('name', 'audience')
      expect(CrmCampaign.count).to eq(1)
    end
  end

  describe 'PATCH update' do
    it 'changes a draft' do
      patch "#{campaigns_path}/#{campaign.id}", headers: headers, as: :json, params: { name: 'Novo nome', content: 'Olá!' }

      expect(response).to have_http_status(:ok)
      expect(campaign.reload).to have_attributes(name: 'Novo nome', content: 'Olá!')
    end

    it 'refuses a started campaign' do
      campaign.update_columns(status: 'running') # rubocop:disable Rails/SkipsModelValidations

      patch "#{campaigns_path}/#{campaign.id}", headers: headers, as: :json, params: { name: 'Novo nome' }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['code']).to eq('not_editable')
      expect(campaign.reload.name).to eq('Retomar leads')
    end
  end

  describe 'DELETE destroy' do
    it 'deletes a draft' do
      delete "#{campaigns_path}/#{campaign.id}", headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      expect(CrmCampaign.exists?(campaign.id)).to be(false)
    end

    it 'refuses a running campaign' do
      campaign.update_columns(status: 'running') # rubocop:disable Rails/SkipsModelValidations

      delete "#{campaigns_path}/#{campaign.id}", headers: headers, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['code']).to eq('not_deletable')
      expect(CrmCampaign.exists?(campaign.id)).to be(true)
    end
  end

  describe 'POST preview' do
    it 'counts the audience and shows a sample, creating nothing' do
      2.times { card }
      clear_enqueued_jobs

      expect do
        post "#{campaigns_path}/preview", headers: headers, as: :json, params: { audience: { funnel_id: funnel.id } }
      end.not_to(change { [CrmCampaign.count, CrmCampaignRecipient.count, CrmOutboundMessage.count, CrmFollowupRun.count] })
      expect(enqueued_jobs.pluck(:job)).not_to include(Crm::Campaigns::ProcessJob, Crm::OutboundDeliveryJob, Crm::Followups::AdvanceJob)

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body).to include('count' => 2, 'max_recipients' => 1000, 'over_limit' => false, 'opted_out_count' => 0, 'account_paused' => false)
      expect(body['sample'].first).to include('title' => 'Proposta Teste', 'stage_name' => 'Novo', 'contact_name' => 'Cliente Teste')
    end

    it 'refuses an invalid audience' do
      post "#{campaigns_path}/preview", headers: headers, as: :json, params: { audience: { funnel_id: create(:crm_funnel).id } }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['code']).to eq('funnel_required')
    end
  end

  describe 'POST start' do
    it 'starts the campaign once' do
      card

      expect { post "#{campaigns_path}/#{campaign.id}/start", headers: headers, as: :json }
        .to have_enqueued_job(Crm::Campaigns::ProcessJob).with(campaign.id)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('status' => 'running', 'recipients_count' => 1)
      expect(response.parsed_body['counts']).to include('pending' => 1)
      expect(response.parsed_body['started_by']).to eq('id' => admin.id, 'name' => admin.name)

      post "#{campaigns_path}/#{campaign.id}/start", headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('code' => 'not_draft', 'message' => I18n.t('crm_campaigns.errors.not_draft'))
    end

    it 'explains why it can not start' do
      post "#{campaigns_path}/#{campaign.id}/start", headers: headers, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['code']).to eq('audience_empty')
      expect(campaign.reload).to be_draft
    end
  end

  describe 'POST cancel' do
    it 'cancels a running campaign' do
      card
      Crm::Campaigns::Launcher.new(campaign, user: admin).start!

      post "#{campaigns_path}/#{campaign.id}/cancel", headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('status' => 'cancelled')
      expect(response.parsed_body['counts']).to include('cancelled' => 1, 'pending' => 0)
    end

    it 'refuses a draft' do
      post "#{campaigns_path}/#{campaign.id}/cancel", headers: headers, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['code']).to eq('not_cancellable')
    end
  end
end
