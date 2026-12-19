require 'rails_helper'

RSpec.describe 'Follow-up queue API', type: :request do
  include_context 'with crm funnel users'

  let(:path) { "#{crm_path}/followup_runs" }
  let(:flow) { create(:crm_followup_flow, :active, account: account, name: 'Retomar contato') }
  let(:conversation) { create(:conversation, account: account, contact: create(:contact, account: account, name: 'Ana Ribeiro')) }
  let!(:later) { waiting_run(conversation, 2.days.from_now) }
  let!(:sooner) { waiting_run(create(:conversation, account: account), 1.hour.from_now) }

  before { create(:inbox_member, user: member, inbox: conversation.inbox) }

  def waiting_run(target, wake_at, **attributes)
    create(:crm_followup_run, flow: flow, conversation: target, status: :waiting, wake_at: wake_at,
                              state: { 'pending_step_id' => 'wait_1' }, **attributes)
  end

  def list(user, params = {})
    get path, params: params, headers: user.create_new_auth_token
    response.parsed_body
  end

  def ids(user, params = {})
    list(user, params)['payload'].pluck('id')
  end

  describe 'GET index' do
    it 'lists only what is in progress, soonest first, with the next step' do
      create(:crm_followup_run, flow: flow, status: :completed)
      create(:crm_followup_run)

      body = list(admin)

      expect(body['payload'].pluck('id')).to eq([sooner.id, later.id])
      expect(body['meta']).to eq('count' => 2, 'current_page' => 1, 'per_page' => 25)
      expect(body['payload'].last).to include('flow_name' => 'Retomar contato', 'paused_at' => nil)
      expect(body.dig('payload', 1, 'conversation')).to include('display_id' => conversation.display_id, 'contact_name' => 'Ana Ribeiro')
      expect(body['payload'].last['next_step']).to include('type' => 'send_message', 'preview' => 'Oi Ana, tudo bem?', 'awaiting_reply' => false)
      expect(body['flows']).to eq([{ 'id' => flow.id, 'name' => 'Retomar contato' }])
    end

    it 'shows agents only the conversations of their inboxes' do
      expect(ids(member)).to eq([later.id])
      expect(list(outsider)).to include('payload' => [], 'flows' => [])
      list(other_admin)
      expect(response).to have_http_status(:unauthorized)
    end

    it 'filters by contact, flow and situation, with the paused ones last' do
      other_flow = create(:crm_followup_flow, :active, account: account)
      paused = waiting_run(conversation, 1.minute.from_now, flow: other_flow, paused_at: Time.current)
      asking = waiting_run(create(:conversation, account: account), 3.days.from_now, state: { 'awaiting_reply_since' => Time.current.iso8601 })

      expect(ids(admin)).to eq([sooner.id, later.id, asking.id, paused.id])
      expect(ids(admin, q: 'ana rib')).to eq([later.id, paused.id])
      expect(ids(admin, q: "##{conversation.display_id}")).to include(later.id, paused.id)
      expect(ids(admin, flow_id: other_flow.id)).to eq([paused.id])
      expect(ids(admin, situation: 'paused')).to eq([paused.id])
      expect(ids(admin, situation: 'awaiting_reply')).to eq([asking.id])
      expect(ids(admin, situation: 'scheduled')).to eq([sooner.id, later.id])
    end

    it 'gives the last page when the asked one no longer exists' do
      stub_const('Crm::Followups::Queue::PER_PAGE', 1)

      body = list(admin, page: 9)

      expect(body['payload'].pluck('id')).to eq([later.id])
      expect(body['meta']).to include('count' => 2, 'current_page' => 2)
    end

    it 'is refused when the Follow-ups module is off' do
      account.disable_features!('crm_followups')

      list(admin)

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'POST pause, resume and cancel' do
    def act(action, run, user)
      post "#{path}/#{run.id}/#{action}", headers: user.create_new_auth_token, as: :json
    end

    def message
      response.parsed_body['message']
    end

    it 'lets an agent of the inbox pause, resume and cancel' do
      act(:pause, later, member)
      expect(response.parsed_body['paused_at']).to be_present
      expect(response.parsed_body['next_step']).to include('at' => nil, 'remaining' => be_within(5).of(2.days.to_i))

      act(:resume, later, member)
      expect(response.parsed_body['paused_at']).to be_nil

      act(:cancel, later, member)
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('status' => 'cancelled', 'end_reason' => 'cancelled_by_agent')
    end

    it 'says why an action does not apply' do
      act(:resume, later, member)
      expect(response).to have_http_status(:unprocessable_entity)
      expect(message).to eq(I18n.t('crm_followups.errors.run_not_paused'))

      2.times { act(:pause, later, member) }
      expect(message).to eq(I18n.t('crm_followups.errors.run_not_pausable'))

      2.times { act(:cancel, later, member) }
      expect(message).to eq(I18n.t('crm_followups.errors.run_not_active'))
    end

    it 'returns 404 for conversations the agent cannot see and for other accounts' do
      act(:pause, sooner, member)
      expect(response).to have_http_status(:not_found)
      act(:cancel, create(:crm_followup_run), admin)
      expect(response).to have_http_status(:not_found)
      expect(sooner.reload).not_to be_paused
    end
  end
end
