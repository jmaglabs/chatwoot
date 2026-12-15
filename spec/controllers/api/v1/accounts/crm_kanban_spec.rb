require 'rails_helper'

RSpec.describe 'Sales board conversation API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:conversation) { create(:conversation, account: account, custom_attributes: { order_id: '1234' }) }
  let(:filter_path) { "/api/v1/accounts/#{account.id}/conversations/filter" }
  let(:stage_key) { 'jmag_crm_stage' }

  it 'sets up, reads and changes the stage without changing the conversation status or other attributes' do
    headers = admin.create_new_auth_token
    display_id = conversation.display_id
    post "/api/v1/accounts/#{account.id}/custom_attribute_definitions",
         params: { attribute_model: 'conversation_attribute', attribute_key: stage_key, attribute_display_name: 'Sales stage',
                   attribute_display_type: 'list', attribute_values: ['Proposal sent'] },
         headers: headers, as: :json
    expect(response).to have_http_status(:ok)

    no_stage = { attribute_key: stage_key, filter_operator: 'is_not_present', values: [], query_operator: nil }
    post filter_path, params: { payload: [no_stage] }, headers: headers, as: :json
    expect(response.parsed_body.fetch('payload').pluck('id')).to include(display_id)

    post "/api/v1/accounts/#{account.id}/conversations/#{display_id}/custom_attributes",
         params: { custom_attributes: { stage_key => 'Proposal sent' }, merge: true }, headers: headers, as: :json
    expect(response).to have_http_status(:ok)

    stage_filter = no_stage.merge(filter_operator: 'equal_to', values: ['Proposal sent'])
    post filter_path, params: { payload: [stage_filter] }, headers: headers, as: :json
    expect(response.parsed_body.fetch('payload').pluck('id')).to include(display_id)
    expect(conversation.reload).to be_open
    expect(conversation.custom_attributes).to eq('order_id' => '1234', stage_key => 'Proposal sent')
  end

  it 'allows a sales stage to trigger an existing automation rule' do
    create(:custom_attribute_definition, account: account, attribute_model: :conversation_attribute,
                                         attribute_display_type: :list, attribute_key: stage_key, attribute_values: ['Proposal sent'])
    label = create(:label, account: account, title: 'proposal_sent')
    create(:automation_rule, account: account, event_name: 'conversation_updated',
                             conditions: [{ attribute_key: stage_key, custom_attribute_type: 'conversation_attribute',
                                            filter_operator: 'equal_to', values: ['Proposal sent'], query_operator: nil }],
                             actions: [{ action_name: 'add_label', action_params: [label.title] }])
    headers = admin.create_new_auth_token
    display_id = conversation.display_id

    perform_enqueued_jobs(only: EventDispatcherJob) do
      post "/api/v1/accounts/#{account.id}/conversations/#{display_id}/custom_attributes",
           params: { custom_attributes: { stage_key => 'Proposal sent' }, merge: true }, headers: headers, as: :json
    end

    expect(response).to have_http_status(:ok)
    expect(conversation.reload.label_list).to include(label.title)
  end
end
