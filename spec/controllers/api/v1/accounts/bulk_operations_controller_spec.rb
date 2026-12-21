require 'rails_helper'

RSpec.describe 'Bulk operations API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:base) { "/api/v1/accounts/#{account.id}/bulk_operations" }
  let(:json) { response.parsed_body }

  def choose(params, user: admin)
    post "#{base}/selection", params: params, headers: user.create_new_auth_token, as: :json
    response.parsed_body['id']
  end

  def run(params, user: admin)
    post base, params: params, headers: user.create_new_auth_token, as: :json
  end

  it 'requires a signed in user' do
    post "#{base}/selection", params: { type: 'Contact', ids: [1] }, as: :json
    expect(response).to have_http_status(:unauthorized)
  end

  describe 'choosing the items' do
    it 'counts the contacts and the conversations a deletion takes along, only from this account' do
      contact = create(:contact, account: account)
      create_list(:conversation, 2, account: account, contact: contact)
      choose({ type: 'Contact', ids: [contact.id, create(:contact).id] })

      expect(json).to include('count' => 1, 'conversations_count' => 2)
    end

    it 'takes everything in the filter, with the same rule as the list' do
      create_list(:contact, 3, :with_email, account: account, last_activity_at: 1.day.ago)
      create(:contact, :with_email, account: account, last_activity_at: nil)
      get "/api/v1/accounts/#{account.id}/contacts", params: { situation: 'active', per_page: 2 }, headers: admin.create_new_auth_token
      total = response.parsed_body.dig('meta', 'count')
      choose({ type: 'Contact', filters: { situation: 'active' } })

      expect(json['count']).to eq(total)
      expect(total).to eq(3)
    end

    it 'needs the companies module for companies' do
      company = create(:company, account: account)
      create(:contact, account: account, company: company)
      account.disable_features!('companies')
      choose({ type: 'Company', ids: [company.id] })
      expect(response).to have_http_status(:forbidden)

      account.enable_features!('companies')
      choose({ type: 'Company', filters: {} })
      expect(json).to include('count' => 1, 'contacts_count' => 1)
    end

    it 'refuses other types, situations and filters' do
      choose({ type: 'User', ids: [admin.id] })
      expect(response).to have_http_status(:unprocessable_entity)
      choose({ type: 'Contact', filters: { situation: 'maybe' } })
      expect(response).to have_http_status(:unprocessable_entity)
      choose({ type: 'Contact', filters: { payload: [{ attribute_key: 'nope', filter_operator: 'equal_to', values: ['x'] }] } })
      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  describe 'changing leads' do
    let!(:mark) { create(:crm_lead_mark, account: account) }
    let(:other) { create(:contact, :with_email, account: account) }

    it 'changes the leads in the name of who asked and says who is not a lead' do
      id = choose({ type: 'Contact', ids: [mark.contact_id, other.id] }, user: agent)
      perform_enqueued_jobs(only: BulkOperations::ProcessJob) do
        run({ selection_id: id, action_name: 'set_lead_status', value: 'lost', lost_reason: 'price' }, user: agent)
      end

      expect(mark.reload).to have_attributes(status: 'lost', lost_reason: 'price', status_changed_by_id: agent.id)
      get "#{base}/#{json['id']}", headers: agent.create_new_auth_token
      expect(json).to include('succeeded' => 1, 'failure_counts' => { 'not_a_lead' => 1 })
    end

    it 'refuses a value that does not exist and an account without the module' do
      id = choose({ type: 'Contact', ids: [mark.contact_id] })
      run({ selection_id: id, action_name: 'set_lead_temperature', value: 'boiling' })
      expect(response.parsed_body).to eq('error' => 'invalid_lead_value')
      run({ selection_id: id, action_name: 'set_lead_status', value: 'lost' })
      expect(response.parsed_body).to eq('error' => 'invalid_lead_value')

      account.disable_features!('crm_leads')
      run({ selection_id: id, action_name: 'set_lead_temperature', value: 'hot' })
      expect(response.parsed_body).to eq('error' => 'unknown_action')
    end
  end

  describe 'deleting' do
    let!(:contacts) { create_list(:contact, 2, :with_email, account: account) }

    it 'deletes what was confirmed and leaves who entered the filter afterwards' do
      id = choose({ type: 'Contact', filters: {} })
      newcomer = create(:contact, :with_email, account: account)
      perform_enqueued_jobs(only: BulkOperations::ProcessJob) { run({ selection_id: id, action_name: 'delete', confirm_count: 2 }) }

      expect(response).to have_http_status(:success)
      expect(account.contacts.ids).to contain_exactly(newcomer.id)
      get "#{base}/#{json['id']}", headers: admin.create_new_auth_token
      expect(json).to include('finished' => true, 'total' => 2, 'succeeded' => 2, 'failures' => [])
    end

    it 'is only for administrators' do
      id = choose({ type: 'Contact', ids: contacts.map(&:id) }, user: agent)
      run({ selection_id: id, action_name: 'delete', confirm_count: 2 }, user: agent)

      expect(response).to have_http_status(:unauthorized)
      expect(BulkOperations::ProcessJob).not_to have_been_enqueued
    end

    it 'is only for administrators for companies too' do
      account.enable_features!('companies')
      id = choose({ type: 'Company', ids: [create(:company, account: account).id] }, user: agent)
      run({ selection_id: id, action_name: 'delete', confirm_count: 1 }, user: agent)

      expect(response).to have_http_status(:unauthorized)
    end

    it 'needs the right quantity' do
      id = choose({ type: 'Contact', ids: contacts.map(&:id) })
      run({ selection_id: id, action_name: 'delete', confirm_count: 3 })

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json['error']).to eq('wrong_count')
    end

    it 'runs a selection only once, and only for the person who chose' do
      id = choose({ type: 'Contact', ids: contacts.map(&:id) })
      run({ selection_id: id, action_name: 'delete', confirm_count: 2 }, user: create(:user, account: account, role: :administrator))
      expect(response).to have_http_status(:gone)

      2.times { run({ selection_id: id, action_name: 'delete', confirm_count: 2 }) }
      expect(response).to have_http_status(:gone)
      expect(BulkOperations::ProcessJob).to have_been_enqueued.once
    end
  end

  describe 'other actions' do
    let(:contact) { create(:contact, account: account) }

    it 'lets an agent put labels' do
      id = choose({ type: 'Contact', ids: [contact.id] }, user: agent)
      run({ selection_id: id, action_name: 'add_labels', labels: [] }, user: agent)
      expect(json['error']).to eq('labels_missing')

      perform_enqueued_jobs(only: BulkOperations::ProcessJob) { run({ selection_id: id, action_name: 'add_labels', labels: ['vip'] }, user: agent) }
      expect(contact.reload.label_list).to eq(['vip'])
    end

    it 'does not block companies nor runs an unknown action' do
      account.enable_features!('companies')
      run({ selection_id: choose({ type: 'Company', ids: [create(:company, account: account).id] }), action_name: 'block' })
      expect(json['error']).to eq('unknown_action')
      run({ selection_id: choose({ type: 'Contact', ids: [contact.id] }), action_name: 'explode' })
      expect(json['error']).to eq('unknown_action')
    end

    it 'exports the marked contacts, only for administrators' do
      run({ selection_id: choose({ type: 'Contact', ids: [contact.id] }, user: agent), action_name: 'export' }, user: agent)
      expect(response).to have_http_status(:unauthorized)

      create(:contact, account: account)
      run({ selection_id: choose({ type: 'Contact', ids: [contact.id] }), action_name: 'export' })
      expect(response).to have_http_status(:success)
      export = account.data_exports.last
      selection = DataExports::ContactSelection.new(account: account, user: admin, options: export.export_options)
      expect(selection.contacts).to contain_exactly(contact)

      get "/api/v1/accounts/#{account.id}/data_exports", headers: admin.create_new_auth_token
      expect(response.body).to include('"contacts_count":1')
      expect(response.body).not_to include('contact_ids')
    end
  end

  it 'shows the progress only to the person who started it' do
    id = choose({ type: 'Contact', ids: [create(:contact, account: account).id] })
    run({ selection_id: id, action_name: 'block' })
    get "#{base}/#{json['id']}", headers: agent.create_new_auth_token

    expect(response).to have_http_status(:not_found)
  end
end
