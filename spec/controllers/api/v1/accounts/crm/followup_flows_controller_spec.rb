require 'rails_helper'

RSpec.describe 'CRM follow-up flows API', type: :request do
  include_context 'with crm funnel users'

  let(:flows_path) { "#{crm_path}/followup_flows" }
  let!(:flow) { create(:crm_followup_flow, account: account, name: 'Retomar contato', created_by: admin) }
  let(:valid_steps) do
    [
      { id: 'w1', type: 'wait', amount: 2, unit: 'days' },
      { id: 'c1', type: 'condition', rule: 'replied', yes: [{ id: 'e1', type: 'end' }],
        no: [{ id: 'm1', type: 'send_message', content: 'Oi {{contact.first_name}}, ainda tem interesse?' }] }
    ]
  end

  before { allow(Crm::Outbound).to receive(:cancel) }

  describe 'GET index' do
    it 'requires a login' do
      get flows_path

      expect(response).to have_http_status(:unauthorized)
    end

    it 'lists the flows of the account with active runs for admins and agents' do
      create(:crm_followup_flow, name: 'Outra conta')
      flow.update_columns(active: true) # rubocop:disable Rails/SkipsModelValidations
      create(:crm_followup_run, flow: flow, status: :waiting, wake_at: 1.day.from_now)
      create(:crm_followup_run, flow: flow, status: :completed)

      [admin, member].each do |user|
        get flows_path, headers: user.create_new_auth_token, as: :json

        expect(response).to have_http_status(:ok)
        payload = response.parsed_body['payload']
        expect(payload.size).to eq(1)
        expect(payload.first).to include('id' => flow.id, 'name' => 'Retomar contato', 'trigger_type' => 'manual', 'active' => true,
                                         'active_runs_count' => 1, 'runs_count' => 2, 'steps_count' => 2,
                                         'legacy_case_step' => false)
        expect(payload.first).not_to have_key('steps')
      end
    end

    it 'flags the flows whose "open a case" step now raises an alert' do
      legacy = [{ 'id' => 'a1', 'type' => 'action', 'kind' => 'open_case', 'title' => 'Ligar' }]
      flow.update_columns(steps: legacy) # rubocop:disable Rails/SkipsModelValidations

      get flows_path, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body['payload'].first).to include('id' => flow.id, 'legacy_case_step' => true)
    end

    it 'refuses users of another account' do
      get flows_path, headers: other_admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'GET show' do
    it 'shows the steps' do
      get "#{flows_path}/#{flow.id}", headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['steps']['blocks'].pluck('id')).to eq(%w[wait_1 msg_1])
      expect(response.parsed_body['created_by']).to eq('id' => admin.id, 'name' => admin.name)
    end

    it 'returns 404 for flows of other accounts' do
      other = create(:crm_followup_flow)

      get "#{flows_path}/#{other.id}", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'POST create' do
    let(:params) do
      { name: 'Sem resposta 48h', trigger_type: 'silence', trigger_config: { silence_hours: 48 }, steps: valid_steps }
    end

    it 'creates a switched-off flow for admins' do
      post flows_path, params: params, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:created)
      created = CrmFollowupFlow.find(response.parsed_body['id'])
      expect(created).to have_attributes(account_id: account.id, active: false, created_by_id: admin.id, stop_on_reply: true,
                                         trigger_config: { 'silence_hours' => 48 })
      expect(created.graph.find('m1')['content']).to eq('Oi {{contact.first_name}}, ainda tem interesse?')
    end

    it 'returns the step errors' do
      steps = valid_steps + [{ id: 'm1', type: 'send_message', content: '' }]

      post flows_path, params: params.merge(steps: steps), headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      body = response.parsed_body
      expect(body['attributes']).to include('steps')
      expect(body['field_errors']['steps']).to include(I18n.t('crm_followups.errors.steps.content_blank'))
      expect(body['step_errors']).to contain_exactly(
        { 'step_id' => 'm1', 'message' => I18n.t('crm_followups.errors.steps.id_duplicated', id: 'm1') },
        { 'step_id' => 'm1', 'message' => I18n.t('crm_followups.errors.steps.content_blank') }
      )
    end

    it 'is forbidden for agents' do
      post flows_path, params: params, headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(CrmFollowupFlow.count).to eq(1)
    end
  end

  describe 'PATCH update' do
    it 'switches the flow on and off and cancels its runs when switched off' do
      patch "#{flows_path}/#{flow.id}", params: { active: true, steps: valid_steps }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
      expect(flow.reload).to be_active
      run = create(:crm_followup_run, flow: flow, status: :waiting, wake_at: 1.day.from_now)

      patch "#{flows_path}/#{flow.id}", params: { active: false }, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to include('active' => false, 'active_runs_count' => 0)
      expect(run.reload).to have_attributes(status: 'cancelled', end_reason: 'flow_deactivated')
    end

    it 'is forbidden for agents and 404 for other accounts' do
      patch "#{flows_path}/#{flow.id}", params: { name: 'X' }, headers: member.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      other = create(:crm_followup_flow)
      patch "#{flows_path}/#{other.id}", params: { name: 'X' }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)
      expect(other.reload.name).not_to eq('X')
    end
  end

  describe 'DELETE destroy' do
    it 'deletes the flow for admins only' do
      delete "#{flows_path}/#{flow.id}", headers: member.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      delete "#{flows_path}/#{flow.id}", headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
      expect(CrmFollowupFlow.exists?(flow.id)).to be(false)
    end
  end

  describe 'POST duplicate' do
    it 'copies the flow switched off with a new name' do
      flow.update!(active: true)

      2.times { post "#{flows_path}/#{flow.id}/duplicate", headers: admin.create_new_auth_token, as: :json }

      expect(response).to have_http_status(:created)
      expect(CrmFollowupFlow.where(account: account).order(:id).pluck(:name, :active)).to eq(
        [['Retomar contato', true], ['Retomar contato (copy)', false], ['Retomar contato (copy 2)', false]]
      )
    end

    it 'is forbidden for agents' do
      post "#{flows_path}/#{flow.id}/duplicate", headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'GET templates' do
    it 'lists the ready-made flows with the numbers of each one to admins only' do
      get "#{flows_path}/templates", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['payload'].find { |item| item['id'] == 'quiet_customer' }).to eq(
        'id' => 'quiet_customer', 'name' => 'Cliente parou de responder',
        'description' => 'Duas mensagens, com 15 horas entre elas, para retomar a conversa.', 'trigger_type' => 'silence',
        'messages_count' => 2, 'duration' => 15.hours.to_i, 'beyond_a_day' => false
      )

      get "#{flows_path}/templates", headers: member.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'POST from_template' do
    def use_template(params, user: admin)
      post "#{flows_path}/from_template", params: params, headers: user.create_new_auth_token, as: :json
    end

    it 'creates a flow switched off, ignoring any design sent by the browser' do
      use_template({ template_id: 'quiet_customer', active: true, name: 'Outro', trigger_config: { silence_hours: 1 }, steps: [] })

      expect(response).to have_http_status(:created)
      expect(response.parsed_body).to include('name' => 'Cliente parou de responder', 'active' => false, 'trigger_type' => 'silence',
                                              'trigger_config' => { 'silence_hours' => 3 }, 'steps_count' => 3)
      expect(CrmFollowupFlow.find(response.parsed_body['id'])).to have_attributes(account_id: account.id, created_by: admin)
    end

    it 'numbers the name when the template was already used' do
      names = Array.new(3) do
        use_template({ template_id: 'quiet_customer' })
        response.parsed_body['name']
      end

      expect(names).to eq(['Cliente parou de responder', 'Cliente parou de responder (2)', 'Cliente parou de responder (3)'])
    end

    it 'asks for a stage of the account when the template starts by stage' do
      stage = funnel.stages.first
      foreign = create(:crm_funnel, :with_stages).stages.first
      [{}, { funnel_id: foreign.funnel_id, stage_id: foreign.id }].each do |ids|
        use_template({ template_id: 'quote_sent', **ids })

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['message']).to eq(I18n.t('crm_followups.errors.trigger_stage'))
      end

      use_template({ template_id: 'quote_sent', funnel_id: funnel.id, stage_id: stage.id })
      expect(response).to have_http_status(:created)
      expect(response.parsed_body['trigger_config']).to eq('funnel_id' => funnel.id, 'stage_id' => stage.id)
    end

    it 'is a 404 for an unknown template and forbidden for agents' do
      use_template({ template_id: 'nope' })
      expect(response).to have_http_status(:not_found)

      use_template({ template_id: 'quiet_customer' }, user: member)
      expect(response).to have_http_status(:unauthorized)
      expect(CrmFollowupFlow.where(account: account).count).to eq(1)
    end
  end

  describe 'GET runs' do
    it 'shows recent runs with their timeline to admins only' do
      conversation = create(:conversation, account: account)
      run = create(:crm_followup_run, flow: flow, conversation: conversation)
      run.events.create!(account: account, kind: 'started', detail: { reason: 'manual' })

      get "#{flows_path}/#{flow.id}/runs", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      item = response.parsed_body['payload'].first
      expect(item).to include('id' => run.id, 'status' => 'running', 'flow_name' => 'Retomar contato', 'current_step_id' => 'wait_1',
                              'current_step_type' => 'wait')
      expect(item['conversation']).to include('display_id' => conversation.display_id)
      expect(item['events'].pluck('kind')).to eq(['started'])

      get "#{flows_path}/#{flow.id}/runs", headers: member.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
    end
  end
end
