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

  # started_by: who wrote first in the conversation; the event exists in both cases.
  def first_response_for(user, value, started_by: :customer)
    conversation = create(:conversation, account: account, inbox: inbox, created_at: 3.hours.ago)
    replied_at = 3.hours.ago + value.seconds
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                     created_at: started_by == :customer ? 3.hours.ago : replied_at + 1.minute)
    create(:reporting_event, account: account, inbox: inbox, user: user, conversation: conversation, name: 'first_response',
                             value: value, event_end_time: replied_at, created_at: 2.hours.ago)
  end

  before do
    rating_for(agent, 5, at: 3.days.ago)
    rating_for(agent, 4, at: 2.days.ago)
    rating_for(agent, 2, feedback: nil)
    rating_for(agent, 1, at: 20.days.ago)
    rating_for(colleague, 1)
    rating_for(colleague, 1)
    first_response_for(agent, 60)
    first_response_for(agent, 120)
    event_for(agent, 'conversation_resolved', 3600)
    first_response_for(colleague, 9000)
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

    it 'leaves out of the first response the conversations the person started' do
      first_response_for(agent, 0, started_by: :person)
      first_response_for(admin, 0, started_by: :person)

      get "/api/v1/accounts/#{account.id}/my_performance", headers: agent.create_new_auth_token
      expect(response.parsed_body['avg_first_response_time']).to eq(90)

      get "/api/v1/accounts/#{account.id}/my_performance", headers: admin.create_new_auth_token
      expect(response.parsed_body['avg_first_response_time']).to be_nil
    end

    describe 'calls' do
      include_context 'with Twilio voice encryption'

      let(:voice_inbox) { create(:channel_twilio_voice, account: account).inbox }

      def call_of(user, **attributes)
        create(:twilio_voice_call, { account: account, inbox: voice_inbox, agent: user, status: 'completed', answered_at: 1.hour.ago,
                                     duration_seconds: 40 }.merge(attributes))
      end

      def calls_of(user)
        get "/api/v1/accounts/#{account.id}/my_performance", headers: user.create_new_auth_token
        response.parsed_body['calls']
      end

      it 'counts the answered calls and the talk time of the signed-in agent only' do
        create(:inbox_member, inbox: voice_inbox, user: agent)
        call_of(agent)
        call_of(agent, status: 'in_progress', duration_seconds: nil)
        call_of(agent, status: 'missed', answered_at: nil, duration_seconds: nil)
        call_of(agent, created_at: 8.days.ago)
        call_of(colleague)
        WhatsappVoiceCall.create!(account: account, inbox: inbox, agent: agent, provider_call_id: 'call-1', status: 'completed',
                                  answered_at: 1.hour.ago, duration_seconds: 20)

        expect(calls_of(agent)).to eq('answered' => 3, 'talk_time' => 60)
      end

      it 'says nothing to who has no inbox with calls' do
        voice_inbox

        expect(calls_of(agent)).to be_nil
        expect(calls_of(admin)).to eq('answered' => 0, 'talk_time' => 0)
      end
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
