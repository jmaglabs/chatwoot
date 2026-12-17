require 'rails_helper'

RSpec.describe 'My performance API (Visão geral)', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:colleague) { create(:user, account: account, role: :agent) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:inbox) { create(:inbox, account: account) }

  def rating_for(user, rating, at: 1.day.ago, feedback: 'Atendimento ótimo')
    contact = create(:contact, account: account, name: "Cliente Fictício #{rating}")
    conversation = create(:conversation, account: account, inbox: inbox, contact: contact, assignee: user)
    message = create(:message, account: account, inbox: inbox, conversation: conversation, content_type: :input_csat)
    create(:csat_survey_response, account: account, conversation: conversation, message: message, contact: contact,
                                  assigned_agent: user, rating: rating, feedback_message: feedback, created_at: at)
  end

  def event_for(user, name, value)
    create(:reporting_event, account: account, inbox: inbox, user: user, name: name, value: value, created_at: 2.hours.ago)
  end

  before do
    rating_for(agent, 5, at: 3.days.ago)
    rating_for(agent, 4, at: 2.days.ago)
    rating_for(agent, 2, feedback: nil)
    rating_for(agent, 1, at: 20.days.ago)
    rating_for(colleague, 1)
    rating_for(colleague, 1)
    event_for(agent, 'first_response', 60)
    event_for(agent, 'first_response', 120)
    event_for(agent, 'conversation_resolved', 3600)
    event_for(colleague, 'first_response', 9000)
    event_for(colleague, 'conversation_resolved', 100)
    event_for(colleague, 'conversation_resolved', 100)
    create(:conversation, account: account, inbox: inbox, assignee: agent, status: :open)
    create(:conversation, account: account, inbox: inbox, assignee: colleague, status: :open)
  end

  describe 'GET /api/v1/accounts/{account.id}/my_performance' do
    it 'returns unauthorized without a session' do
      get "/api/v1/accounts/#{account.id}/my_performance"

      expect(response).to have_http_status(:unauthorized)
    end

    it 'gives an agent only their own CSAT and numbers of the period' do
      get "/api/v1/accounts/#{account.id}/my_performance", headers: agent.create_new_auth_token, params: { period: '7d' }

      expect(response).to have_http_status(:success)
      body = response.parsed_body
      expect(body['csat']).to eq('average' => 3.7, 'satisfied_percent' => 67, 'count' => 3)
      expect(body['latest_ratings'].pluck('rating')).to contain_exactly(5, 4, 2)
      expect(body['latest_ratings'].first.keys).to contain_exactly('id', 'rating', 'feedback_message', 'created_at', 'conversation_id', 'contact')
      expect(body.slice('period', 'resolved_count', 'avg_first_response_time', 'avg_resolution_time'))
        .to eq('period' => '7d', 'resolved_count' => 1, 'avg_first_response_time' => 90, 'avg_resolution_time' => 3600)
      # the open conversations of the ratings plus the one created above
      expect(body['open_assigned_count']).to eq(Conversation.where(account: account, assignee: agent).open.count)
    end

    it 'ignores a user id of someone else: still the signed-in agent' do
      get "/api/v1/accounts/#{account.id}/my_performance",
          headers: agent.create_new_auth_token, params: { period: '7d', user_id: colleague.id, assignee_id: colleague.id }

      body = response.parsed_body
      expect(body['csat']['count']).to eq(3)
      expect(body['latest_ratings'].pluck('rating')).not_to include(1)
      expect(body['resolved_count']).to eq(1)
    end

    it 'shows an admin only their own numbers in this block' do
      get "/api/v1/accounts/#{account.id}/my_performance", headers: admin.create_new_auth_token

      body = response.parsed_body
      expect(body['csat']).to eq('average' => nil, 'satisfied_percent' => nil, 'count' => 0)
      expect(body['latest_ratings']).to eq([])
      expect(body['resolved_count']).to eq(0)
      expect(body['avg_first_response_time']).to be_nil
    end

    it 'widens to 30 days and falls back to 7 days for an unknown period' do
      get "/api/v1/accounts/#{account.id}/my_performance", headers: agent.create_new_auth_token, params: { period: '30d' }
      expect(response.parsed_body['csat']['count']).to eq(4)

      get "/api/v1/accounts/#{account.id}/my_performance", headers: agent.create_new_auth_token, params: { period: '1y' }
      expect(response.parsed_body['period']).to eq('7d')
    end

    it 'does not show numbers of another account' do
      other_account = create(:account)
      create(:account_user, account: other_account, user: agent)

      get "/api/v1/accounts/#{other_account.id}/my_performance", headers: agent.create_new_auth_token

      expect(response.parsed_body['csat']['count']).to eq(0)
    end
  end

  describe 'GET /api/v1/accounts/{account.id}/my_performance/ratings' do
    it 'lists only the ratings of the signed-in agent, newest first' do
      get "/api/v1/accounts/#{account.id}/my_performance/ratings",
          headers: agent.create_new_auth_token, params: { period: '30d', user_id: colleague.id }

      expect(response).to have_http_status(:success)
      body = response.parsed_body
      expect(body['count']).to eq(4)
      expect(body['page']).to eq(1)
      expect(body['ratings'].pluck('rating')).to eq([2, 4, 5, 1])
      expect(body['ratings'].pluck('contact').pluck('name')).to all(start_with('Cliente Fictício'))
    end
  end
end
