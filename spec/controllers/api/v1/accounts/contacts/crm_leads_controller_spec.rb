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

  describe 'status and temperature' do
    it 'changes both, with who did it' do
      create(:crm_lead_mark, account: account, contact: contact)
      patch path, params: { status: 'contacted', temperature: 'warm' }, headers: headers, as: :json

      expect(response.parsed_body).to include('status' => 'contacted', 'temperature' => 'warm', 'status_changed_by_name' => agent.available_name)
      patch path, params: { temperature: nil }, headers: headers, as: :json
      expect(response.parsed_body).to include('status' => 'contacted', 'temperature' => nil)
    end

    it 'asks why the lead was lost, and saves nothing until then' do
      mark = create(:crm_lead_mark, account: account, contact: contact)
      patch path, params: { temperature: 'cold', status: 'lost' }, headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      patch path, params: { status: 'lost', lost_reason: 'other' }, headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(mark.reload).to have_attributes(status: 'new', temperature: nil)

      patch path, params: { status: 'lost', lost_reason: 'other', lost_reason_text: 'Mudou de cidade' }, headers: headers, as: :json
      expect(response.parsed_body).to include('status' => 'lost', 'lost_reason' => 'other', 'lost_reason_text' => 'Mudou de cidade')
    end

    it 'refuses a contact that is not a lead, and an account without the module' do
      patch path, params: { status: 'contacted' }, headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)

      account.disable_features!('crm_leads')
      patch path, params: { status: 'contacted' }, headers: headers, as: :json
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'full record' do
    let!(:mark) { create(:crm_lead_mark, account: account, contact: contact) }

    it 'saves the interest, the value, the next step and the close date, and clears them' do
      next_at = 2.days.from_now.change(usec: 0)
      patch path, params: { interest: '  Plano   anual ', estimated_value_cents: 150_000, next_step: 'Enviar proposta',
                            next_step_at: next_at.iso8601, expected_close_on: '2027-01-15', status: 'qualified' },
                  headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('interest' => 'Plano anual', 'estimated_value_cents' => 150_000, 'next_step' => 'Enviar proposta',
                                              'next_step_at' => next_at.iso8601, 'expected_close_on' => '2027-01-15',
                                              'next_step_overdue' => false, 'status' => 'qualified')

      patch path, params: { interest: '', estimated_value_cents: nil, next_step_at: nil }, headers: headers, as: :json
      expect(mark.reload).to have_attributes(interest: nil, estimated_value_cents: nil, next_step_at: nil, next_step: 'Enviar proposta')
    end

    it 'says when the next step is late, only for an open lead' do
      mark.update!(next_step: 'Ligar', next_step_at: 1.hour.ago)
      get path, headers: headers, as: :json
      expect(response.parsed_body['next_step_overdue']).to be(true)

      mark.change_status!('customer', user: agent)
      get path, headers: headers, as: :json
      expect(response.parsed_body['next_step_overdue']).to be(false)
    end

    it 'refuses values out of bounds and dates it cannot read, saving nothing' do
      patch path, params: { estimated_value_cents: -1, interest: 'X' }, headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      patch path, params: { next_step: 'a' * 256 }, headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      patch path, params: { expected_close_on: '2027-13-45', interest: 'X' }, headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_leads.errors.date_invalid'))
      expect(mark.reload.interest).to be_nil
    end

    it 'brings the owner, the cards of the visible funnels and the history only when asked' do
      CrmContactOwner.create!(account: account, contact: contact, user: agent)
      mine = create(:crm_funnel, :with_stages, account: account, name: 'Vendas')
      create(:crm_funnel_member, funnel: mine, user: agent)
      create(:crm_task, funnel: mine, contact: contact, title: 'Proposta', value_cents: 1500)
      create(:crm_task, funnel: mine, stage: mine.stages.won.first, contact: contact, title: 'Plano', value_cents: 700)
      create(:crm_task, funnel: create(:crm_funnel, :with_stages, account: account), contact: contact, value_cents: 90_000)
      mark.change_status!('contacted', user: agent)
      mark.change_temperature!('warm', reason: 'auto_cooling')

      get path, headers: headers, as: :json
      expect(response.parsed_body).not_to have_key('cards')

      get path, params: { details: true }, headers: headers
      body = response.parsed_body
      expect(body['owner']).to eq('id' => agent.id, 'available_name' => agent.available_name)
      expect(body['card_totals']).to eq('open' => 1500, 'won' => 700)
      expect(body['cards'].pluck('title')).to contain_exactly('Proposta', 'Plano')
      expect(body['cards'].find { |card| card['title'] == 'Plano' }).to include('funnel_name' => 'Vendas', 'stage_name' => 'Ganho',
                                                                                'stage_kind' => 'won')
      expect(body['history'].map { |change| change.slice('field', 'to', 'reason', 'user_name') }).to eq(
        [{ 'field' => 'temperature', 'to' => 'warm', 'reason' => 'auto_cooling', 'user_name' => nil },
         { 'field' => 'status', 'to' => 'contacted', 'reason' => nil, 'user_name' => agent.available_name }]
      )
    end

    it 'shows no cards when the funnels module is off' do
      funnel = create(:crm_funnel, :with_stages, account: account)
      create(:crm_funnel_member, funnel: funnel, user: agent)
      create(:crm_task, funnel: funnel, contact: contact, value_cents: 1500)
      account.disable_features!('crm_funnels')

      get path, params: { details: true }, headers: headers
      expect(response.parsed_body).to include('cards' => [], 'card_totals' => { 'open' => 0, 'won' => 0 })
    end
  end

  it 'requires a user of the account' do
    get path, as: :json
    expect(response).to have_http_status(:unauthorized)

    get path, headers: create(:user, account: create(:account)).create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
  end
end
