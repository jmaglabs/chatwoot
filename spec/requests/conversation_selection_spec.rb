require 'rails_helper'

# "Selecionar todas": the ids of the whole list, not only the pages the dashboard loaded.
RSpec.describe 'Conversation selection', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:other_inbox) { create(:inbox, account: account) }

  before { create(:inbox_member, user: agent, inbox: inbox) }

  def selection(user: admin, **params)
    get "/api/v1/accounts/#{account.id}/conversations/selection", params: params, headers: user.create_new_auth_token, as: :json
    expect(response).to have_http_status(:success)
    response.parsed_body['payload']
  end

  def filter_selection(payload, user: admin)
    post "/api/v1/accounts/#{account.id}/conversations/filter_selection",
         params: { payload: payload }, headers: user.create_new_auth_token, as: :json
    response
  end

  it 'gives every conversation of the tab, more than one page of the list' do
    open_ones = create_list(:conversation, 27, account: account, inbox: inbox)
    create(:conversation, account: account, inbox: inbox, status: :resolved)

    result = selection(assignee_type: 'all', status: 'open')

    expect(result['ids']).to match_array(open_ones.map(&:display_id))
    expect(result).to include('count' => 27, 'truncated' => false, 'inbox_ids' => [inbox.id])
  end

  it 'follows the tab, the inbox and the label of the list' do
    unassigned = create(:conversation, account: account, inbox: inbox, assignee: nil)
    assigned = create(:conversation, account: account, inbox: inbox, assignee: agent)
    elsewhere = create(:conversation, account: account, inbox: other_inbox, assignee: nil)
    labelled = create(:conversation, account: account, inbox: other_inbox, assignee: agent)
    labelled.update!(label_list: ['vip'])

    expect(selection(assignee_type: 'unassigned')['ids']).to contain_exactly(unassigned.display_id, elsewhere.display_id)
    expect(selection(assignee_type: 'all', inbox_id: inbox.id)['ids']).to contain_exactly(unassigned.display_id, assigned.display_id)
    expect(selection(assignee_type: 'all', labels: ['vip'])['ids']).to eq([labelled.display_id])
  end

  it 'gives an agent only the conversations they may see' do
    visible = create(:conversation, account: account, inbox: inbox)
    create(:conversation, account: account, inbox: other_inbox)

    result = selection(user: agent, assignee_type: 'all')

    expect(result).to include('ids' => [visible.display_id], 'count' => 1)
  end

  it 'gives every conversation that matches an advanced filter' do
    create_list(:conversation, 3, account: account, inbox: inbox, status: :pending)
    create(:conversation, account: account, inbox: inbox, status: :open)
    filter = { attribute_key: 'status', filter_operator: 'equal_to', values: ['pending'], query_operator: nil }

    filter_selection([filter])

    expect(response).to have_http_status(:success)
    expect(response.parsed_body['payload']).to include('count' => 3)
    expect(response.parsed_body['payload']['ids'].size).to eq(3)
  end

  it 'refuses an invalid filter' do
    filter = { attribute_key: 'status', filter_operator: 'unknown', values: ['pending'], query_operator: nil }

    expect(filter_selection([filter])).to have_http_status(:unprocessable_entity)
  end

  it 'stops at the limit and says the list was cut' do
    stub_const('Conversations::SelectionIds::LIMIT', 2)
    create_list(:conversation, 3, account: account, inbox: inbox)

    result = selection(assignee_type: 'all')

    expect(result['ids'].size).to eq(2)
    expect(result).to include('count' => 3, 'truncated' => true, 'limit' => 2)
  end
end
