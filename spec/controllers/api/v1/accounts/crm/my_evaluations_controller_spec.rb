require 'rails_helper'

# "Minhas avaliações" of the Visão geral, with the suggestions the AI writes from the ratings.
RSpec.describe 'CRM my evaluations API', type: :request do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/my_evaluations" }
  let(:setting) { CrmAiAuditSetting.for!(account) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:answer) do
    { suggestions: [{ title: 'Confirme o pedido', text: 'Repita o combinado; ligue para 21 99999-0000 só se pedirem.' }] }.to_json
  end

  around { |example| travel_to(Time.zone.local(2026, 12, 20, 15)) { example.run } }

  before do
    setting.update!(share_with_agents: true)
    allow(Crm::Ai::Client).to receive_messages(new: client, account_blocked_reason: nil)
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: answer, usage: nil))
  end

  def review(person = agent, **attributes)
    create(:crm_ai_audit_review, account: account, agent: person, report_date: Date.current, **attributes)
  end

  def show(user = agent, **params)
    get path, params: params, headers: user.create_new_auth_token
    response.parsed_body
  end

  # Only the writing: other jobs of the test would reach the internet.
  def write
    perform_enqueued_jobs(only: Crm::Ai::EvaluationCoachingJob)
  end

  def coaching(user = agent)
    show(user)['coaching']
  end

  it 'gives only the own ratings: the averages and the 15 latest, 5 a page' do
    review(score: 2, report_date: Date.current - 40)
    mine = (1..16).map { |number| review(score: 8, report_date: Date.current - 17 + number) }
    review(admin, score: 1)
    review(score: nil, status: 'no_customer')
    review(score: 1, handled_by: 'ai')

    body = show(agent, user_id: admin.id, agent_id: admin.id)
    expect(body).to include('available' => true, 'user_id' => agent.id)
    expect(body['recent']).to eq('count' => 16, 'average' => 8.0, 'days' => 30)
    expect(body['total']).to eq('count' => 17, 'average' => 7.6)
    expect(body['meta']).to eq('count' => 15, 'page' => 1, 'pages' => 3, 'per_page' => 5)
    expect(body['ratings'].pluck('id')).to eq(mine.last(5).reverse.map(&:id))
    expect(show(admin)['total']['count']).to eq(1)
  end

  it 'stops at the 15th, whatever page is asked' do
    mine = (1..16).map { |number| review(report_date: Date.current - 17 + number) }

    last = show(agent, page: 99)

    expect(last['meta']['page']).to eq(3)
    expect(last['ratings'].pluck('id')).to eq(mine[1, 5].reverse.map(&:id))
  end

  it 'shows attendants only when the administrator shares the ratings' do
    review
    review(admin)
    setting.update!(share_with_agents: false)

    expect(show).to eq('available' => false)
    expect(show(admin)['available']).to be(true)
  end

  it 'is not there for who has no rating while the audit is off' do
    setting.update!(enabled: false)
    expect(show).to eq('available' => false)

    setting.update!(enabled: true)
    expect(show).to include('available' => true, 'ratings' => [], 'coaching' => include('state' => 'few'))
  end

  it 'refuses who is not of the account' do
    get path, headers: create(:user, account: create(:account)).create_new_auth_token

    expect(response).to have_http_status(:unauthorized)
  end

  it 'asks for one writing, from three ratings on' do
    2.times { review }
    expect { expect(coaching).to include('state' => 'few', 'min_ratings' => 3) }.not_to have_enqueued_job

    review
    expect { 2.times { expect(coaching['state']).to eq('writing') } }
      .to have_enqueued_job(Crm::Ai::EvaluationCoachingJob).with(account.id, agent.id).exactly(:once)
    expect(client).not_to have_received(:chat)
  end

  it 'writes the suggestions from the ratings, with the main AI, hiding phone numbers' do
    3.times { review(summary: 'Não confirmou o prazo.', improvement: 'Confirme o prazo.', channel: 'call') }
    coaching
    write

    expect(Crm::Ai::Client).to have_received(:new).with(account: account, feature: 'evaluation_coach', source: agent)
    expect(client).to have_received(:chat).with(hash_including(prompt: include('phone call | Não confirmou o prazo. | tip: Confirme o prazo.'))).once
    written = coaching
    expect(written).to include('state' => 'ready')
    expect(written['suggestions'].first).to include('title' => 'Confirme o pedido')
    expect(written['suggestions'].first['text']).not_to include('99999-0000')
  end

  it 'writes again only with new ratings, at most once a day' do
    3.times { review }
    coaching
    write

    travel 25.hours
    expect { expect(coaching['state']).to eq('ready') }.not_to have_enqueued_job

    review
    expect { expect(coaching).to include('state' => 'writing', 'suggestions' => [include('title' => 'Confirme o pedido')]) }
      .to have_enqueued_job(Crm::Ai::EvaluationCoachingJob)
    write

    review
    travel 1.hour
    expect { expect(coaching['state']).to eq('ready') }.not_to have_enqueued_job
  end

  it 'waits before asking again after the AI failed' do
    3.times { review }
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('timeout', usage: nil))
    coaching
    write

    expect { expect(coaching).to include('state' => 'unavailable', 'suggestions' => []) }.not_to have_enqueued_job
    expect(CrmAiEvaluationCoaching.find_by!(user_id: agent.id).error_code).to eq('timeout')

    travel 7.hours
    expect { coaching }.to have_enqueued_job(Crm::Ai::EvaluationCoachingJob)
  end

  it 'keeps the failure of an answer that cannot be read, and of an error on the way' do
    3.times { review }
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: 'não sei', usage: nil))
    coaching
    write
    expect(CrmAiEvaluationCoaching.find_by!(user_id: agent.id).error_code).to eq('bad_answer')

    travel 7.hours
    expect { coaching }.not_to have_enqueued_job

    travel 18.hours
    allow(client).to receive(:chat).and_raise(ArgumentError, 'boom')
    coaching
    expect { write }.not_to raise_error
    expect(CrmAiEvaluationCoaching.find_by!(user_id: agent.id).error_code).to eq('internal')
  end

  it 'waits a day after an empty answer, which was already paid for' do
    3.times { review }
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('empty_reply', usage: nil))
    coaching
    write

    travel 7.hours
    expect { coaching }.not_to have_enqueued_job

    travel 18.hours
    expect { coaching }.to have_enqueued_job(Crm::Ai::EvaluationCoachingJob)
  end

  it 'asks nothing while the AI of the account cannot run' do
    3.times { review }
    allow(Crm::Ai::Client).to receive(:account_blocked_reason).and_return(:over_budget)

    expect { expect(coaching['state']).to eq('unavailable') }.not_to have_enqueued_job
    expect(CrmAiEvaluationCoaching.count).to eq(0)
  end

  it 'keeps one writing per person when two screens create it at once' do
    row = CrmAiEvaluationCoaching.create!(account_id: account.id, user_id: agent.id)

    expect(CrmAiEvaluationCoaching.create_or_find_by!(account_id: account.id, user_id: agent.id)).to eq(row)
  end
end
