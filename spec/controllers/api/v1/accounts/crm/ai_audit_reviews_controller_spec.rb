require 'rails_helper'

RSpec.describe 'CRM AI audit reviews API', type: :request do
  include_context 'with Twilio voice encryption'

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_audit_reviews" }
  let(:day) { Date.new(2026, 12, 18) }

  before { CrmAiAuditSetting.for!(account) }

  def review(**)
    create(:crm_ai_audit_review, account: account, report_date: day, **)
  end

  def list(user: admin, **params)
    get path, params: { since: '2026-12-01', until: '2026-12-31' }.merge(params), headers: user.create_new_auth_token
    response.parsed_body
  end

  it 'lists the ratings of the period, newest first, with the count and the average' do
    conversation = create(:conversation, account: account)
    old = review(report_date: day - 1.day, score: 5, agent: agent, subject: conversation, conversation: conversation, summary: 'Demorou.')
    recent = review(score: 8)
    review(report_date: Date.new(2026, 11, 30))
    create(:crm_ai_audit_review, report_date: day)

    body = list
    expect(body['payload'].pluck('id')).to eq([recent.id, old.id])
    expect(body['meta']).to include('count' => 2, 'average' => 6.5, 'page' => 1, 'pages' => 1, 'per_page' => 25)
    expect(body['meta']['authors']['people'].pluck('id')).to contain_exactly(admin.id, agent.id)
    expect(body['payload'].last).to include('date' => '2026-12-17', 'score' => 5.0, 'agent_name' => agent.available_name, 'summary' => 'Demorou.',
                                            'conversation_id' => conversation.display_id, 'contact_name' => conversation.contact.name,
                                            'inbox_name' => conversation.inbox.name)
  end

  it 'filters by kind, who attended and score, and pages' do
    stub_const('Crm::Ai::AuditReviews::PER_PAGE', 1)
    ai_agent = create(:crm_ai_agent, account: account)
    low = review(score: 3, agent: agent)
    machine = review(score: 9, handled_by: 'ai', crm_ai_agent: ai_agent)
    call = review(score: nil, channel: 'call', status: 'no_transcript', agent: agent,
                  subject: create(:twilio_voice_call, inbox: create(:channel_twilio_voice, account: account).inbox))

    expect(list(channel: 'call')['payload'].pluck('id')).to eq([call.id])
    expect(list(handled_by: 'ai', handler_id: ai_agent.id)['payload'].pluck('id')).to eq([machine.id])
    expect(list(handled_by: 'human', handler_id: agent.id)['meta']['count']).to eq(2)
    expect(list(score: 'low')['payload'].pluck('id')).to eq([low.id])
    expect(list(score: 'unrated')['payload'].pluck('id')).to eq([call.id])
    expect(list(score: 'rated', page: 99)).to include('payload' => [include('id' => low.id)], 'meta' => include('page' => 2, 'pages' => 2))
  end

  it 'lists the ratings of one conversation and its calls, of any day' do
    conversation = create(:conversation, account: account)
    old = review(report_date: Date.new(2025, 1, 2), subject: conversation, conversation: conversation, agent: agent)
    call = review(subject: create(:twilio_voice_call, inbox: create(:channel_twilio_voice, account: account).inbox), channel: 'call',
                  conversation: conversation)
    unrated = review(report_date: day - 1.day, score: nil, status: 'no_customer', subject: conversation, conversation: conversation)
    review
    create(:crm_ai_audit_review, conversation: create(:conversation, display_id: conversation.display_id + 100))
    of = ->(**params) { list(since: nil, until: nil, conversation_id: conversation.display_id, **params)['payload'].pluck('id') }

    expect(of.call).to eq([call.id, unrated.id, old.id])
    expect(of.call(score: 'rated')).to eq([call.id, old.id])
    expect(of.call(conversation_id: conversation.display_id + 100)).to eq([])
    expect(of.call(conversation_id: '9' * 18)).to eq([])

    CrmAiAuditSetting.for(account).update!(share_with_agents: true)
    expect(of.call(user: agent)).to eq([old.id])
  end

  it 'ignores a filter that is not one' do
    rating = review(agent: agent)

    [{ handled_by: 'human', handler_id: '9' * 30 }, { handler_id: { a: 1 } }, { channel: ['call'], page: { a: 1 } }, { page: '9' * 30 },
     { handled_by: ['ai'], score: { a: 1 } }].each do |params|
      expect(list(**params)['payload'].pluck('id')).to eq([rating.id])
    end
    expect(list(since: ['2026-12-01'])).to eq('error' => 'invalid_period')

    get "#{path}/#{'9' * 30}", headers: admin.create_new_auth_token
    expect(response).to have_http_status(:not_found)
  end

  it 'shows one rating with its criteria and where the call opens' do
    criterion, other = CrmAiAuditCriterion.where(account_id: account.id).ordered.first(2)
    call = create(:twilio_voice_call, inbox: create(:channel_twilio_voice, account: account).inbox)
    rating = review(channel: 'call', subject: call, agent: agent, scores: { criterion.id.to_s => 8 }, improvement: 'Confirme o prazo.',
                    excerpt: 'Bom dia', call_data: { 'direction' => 'inbound', 'duration_seconds' => 70 })

    get "#{path}/#{rating.id}", headers: admin.create_new_auth_token

    expect(response).to have_http_status(:ok)
    body = response.parsed_body
    expect(body).to include('improvement' => 'Confirme o prazo.', 'excerpt' => 'Bom dia', 'call_data' => include('duration_seconds' => 70))
    expect(body['criteria']).to eq([{ 'id' => criterion.id, 'name' => criterion.name, 'scale' => criterion.scale, 'weight' => criterion.weight,
                                      'score' => 8.0 }])
    expect(body['criteria'].pluck('id')).not_to include(other.id)
    expect(body['call']).to include('key' => "twilio-#{call.id}", 'display_id' => call.display_id)
  end

  it 'keeps the rating of a call deleted later' do
    call = create(:twilio_voice_call, inbox: create(:channel_twilio_voice, account: account).inbox)
    rating = review(channel: 'call', subject: call)
    call.delete

    get "#{path}/#{rating.id}", headers: admin.create_new_auth_token

    expect(response.parsed_body).to include('call' => nil, 'contact_name' => nil, 'conversation_id' => nil)
  end

  it 'shows an attendant only their own ratings, and only when the administrator shares them' do
    own = review(agent: agent)
    other = review(agent: admin)
    by_ai = review(agent: agent, handled_by: 'ai')
    list(user: agent)
    expect(response).to have_http_status(:unauthorized)

    CrmAiAuditSetting.for(account).update!(share_with_agents: true)
    body = list(user: agent)
    expect(body['payload'].pluck('id')).to eq([own.id])
    expect(body['meta']['authors']).to be_nil
    { own => :ok, other => :not_found, by_ai => :not_found }.each do |rating, status|
      get "#{path}/#{rating.id}", headers: agent.create_new_auth_token
      expect(response).to have_http_status(status)
    end
  end

  it 'refuses an invalid period, another account and a visitor' do
    [{ since: 'x' }, { since: '2026-12-31', until: '2026-12-01' }, { since: '2024-01-01' }].each do |period|
      list(**period)
      expect(response).to have_http_status(:unprocessable_entity)
    end
    get "#{path}/#{create(:crm_ai_audit_review).id}", headers: admin.create_new_auth_token
    expect(response).to have_http_status(:not_found)
    get path
    expect(response).to have_http_status(:unauthorized)
  end
end
