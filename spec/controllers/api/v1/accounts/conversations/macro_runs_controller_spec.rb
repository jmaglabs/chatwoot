require 'rails_helper'

RSpec.describe 'Macro runs API', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent, name: 'Ana') }
  let(:conversation) { create(:conversation, account: account) }
  let(:run) { create(:macro_run, account: account, conversation: conversation, user: agent) }
  let(:url) { "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/macro_runs" }

  before do
    create(:inbox_member, user: agent, inbox: conversation.inbox)
    run
  end

  it 'lists the macros that wait in the conversation' do
    create(:macro_run, account: account, conversation: conversation, status: :cancelled)
    get url, headers: agent.create_new_auth_token

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['payload']).to eq([{ 'id' => run.id, 'macro_id' => run.macro_id, 'macro_name' => 'Fechar sem resposta',
                                                     'started_by' => 'Ana', 'wake_at' => run.wake_at.to_i }])
  end

  it 'cancels, and a second cancel is not an error' do
    2.times do
      post "#{url}/#{run.id}/cancel", headers: agent.create_new_auth_token
      expect(response).to have_http_status(:ok)
    end

    expect(run.reload).to have_attributes(status: 'cancelled', cancelled_by: agent)
  end

  it 'does not cancel the run of another conversation' do
    other = create(:macro_run, account: account)
    post "#{url}/#{other.id}/cancel", headers: agent.create_new_auth_token

    expect(response).to have_http_status(:not_found)
    expect(other.reload).to be_waiting
  end

  it 'is only for people who see the conversation' do
    outsider = create(:user, account: account, role: :agent)
    get url
    expect(response).to have_http_status(:unauthorized)
    post "#{url}/#{run.id}/cancel", headers: outsider.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)
    expect(run.reload).to be_waiting
  end
end
