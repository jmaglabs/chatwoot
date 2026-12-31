require 'rails_helper'

# Readings are only queued here: no AI call is made.
RSpec.describe Crm::AiTeam::Agents::Curator do
  include ActiveJob::TestHelper

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:sales) { create(:inbox, account: account, name: '[TESTE] Vendas') }
  let!(:setting) do
    create(:crm_ai_setting, :active, account: account, self_learning_enabled: true, self_learning_confirm_cents: 100)
  end

  def ask(question)
    Crm::AiTeam.in_account_language(account) { described_class.new(account: account, user: admin).answer(question, history: []) }
  end

  def central_ask(question)
    thread = CrmAiTeamThread.create!(account: account, user: admin)
    Crm::AiTeam::Central.new(admin.account_users.find_by(account: account)).ask(thread, question)
  end

  before do
    allow(Crm::Ai::Client).to receive(:account_blocked_reason).and_return(nil)
    allow(Crm::Ai::Pricing).to receive(:cost_cents).and_return(0.5)
  end

  it 'is picked by the Central for a request to learn from the conversations' do
    ['Analise as conversas recentes', 'Aprenda com as conversas desta semana', 'Leia as conversas da caixa Vendas',
     'Curador, como está?'].each do |text|
      expect(Crm::AiTeam::Router.pick(text)).to eq('curator'), text
    end
  end

  it 'starts a cheap reading at once, in the background, and says the cost' do
    learning_conversation(account, at: 1.day.ago, inbox: sales)

    reply = nil
    expect { reply = ask('Analise as conversas recentes') }.to have_enqueued_job(Crm::Ai::DailyReadingJob)

    run = CrmAiBackgroundRun.last
    expect(reply.content).to include('Comecei a ler 1 conversa (os últimos 7 dias)')
    expect(reply.content).to include('US$ 0,01').and include('eu paro sozinho').and include('Eu só sugiro')
    expect(reply.actions.first).to include(type: 'learning_run', run_id: run.id, state: 'running')
    expect(reply.actions.last).to include(type: 'link', route: 'crm_ai_knowledge', query: { aba: 'aprovar' })
    expect(reply.payload).to include(run_id: run.id, count: 1)
  end

  it 'proposes a reading above the amount of confirmation and starts it when approved' do
    # On a Monday, yesterday is not in "esta semana".
    travel_to Time.zone.local(2026, 12, 16, 12)
    3.times { learning_conversation(account, at: 1.day.ago, inbox: sales) }
    setting.update!(self_learning_confirm_cents: 1)

    message = central_ask('Aprenda com as conversas desta semana da caixa Vendas')

    expect(CrmAiBackgroundRun.count).to eq(0)
    expect(message.content).to include('Encontrei 3 conversas para ler').and include('(esta semana, caixa [TESTE] Vendas)')
    activity = CrmAiTeamActivity.find(message.actions.first['activity_id'])
    expect(activity).to have_attributes(agent_kind: 'curator', kind: 'proposal', status: 'proposed')
    expect(activity.payload).to include('inbox_id' => sales.id, 'count' => 3)

    result = Crm::AiTeam::Decision.new(activity, admin.account_users.find_by(account: account)).approve!.result
    expect(result).to include('queued' => 3, 'run_id' => CrmAiBackgroundRun.last.id)
    expect(message.reload.actions.last).to include('type' => 'learning_run', 'run_id' => result['run_id'], 'state' => 'running')
  end

  it 'reads up to the one limit of the card and says so' do
    3.times { learning_conversation(account, at: 1.day.ago, inbox: sales) }
    setting.update!(self_learning_daily_limit: 2)

    reply = ask('Analise as conversas recentes')
    expect(reply.payload).to include(count: 2)
    expect(reply.content).to include('O período tem 3 conversas. Leio as 2 mais recentes')
    CrmAiBackgroundRun.sole.finish!

    setting.update!(self_learning_confirm_cents: 0)
    message = central_ask('Analise as conversas recentes')
    expect(message.content).to include('O período tem 3 conversas. Leio as 2 mais recentes')
    activity = CrmAiTeamActivity.find(message.actions.first['activity_id'])
    result = Crm::AiTeam::Decision.new(activity, admin.account_users.find_by(account: account)).approve!.result
    expect(result).to include('queued' => 2)
  end

  it 'does not approve while another reading runs' do
    learning_conversation(account, at: 1.day.ago, inbox: sales)
    setting.update!(self_learning_confirm_cents: 0)
    activity = CrmAiTeamActivity.find(central_ask('Analise as conversas recentes').actions.first['activity_id'])
    Crm::Ai::SelfLearningRequest.start!(account, Crm::Ai::SelfLearningTargets.new(account))

    decision = Crm::AiTeam::Decision.new(activity, admin.account_users.find_by(account: account))
    expect { Crm::AiTeam.in_account_language(account) { decision.approve! } }
      .to raise_error(Crm::AiTeam::Decision::Failed, /leitura em andamento/)
  end

  it 'does not read the whole history or a year, and says how to ask for a period' do
    learning_conversation(account, at: 200.days.ago, inbox: sales)

    ['Aprenda com todo o histórico', 'Leia todas as conversas', 'Aprenda com as conversas do último ano'].each do |text|
      expect(ask(text).content).to include('Não leio o histórico inteiro de uma vez'), text
    end
    expect(CrmAiBackgroundRun.count).to eq(0)
  end

  it 'reads all the conversations of a period, and an inbox by number' do
    learning_conversation(account, at: 20.days.ago, inbox: sales)

    expect(ask('Analise as conversas recentes').content).to include('Não há conversas novas')
    reply = ask("Leia todas as conversas dos últimos 30 dias da caixa #{sales.id}")
    expect(reply.content).to include('Comecei a ler 1 conversa').and include('caixa [TESTE] Vendas)')
    expect(CrmAiBackgroundRun.last.details).to include('inbox_id' => sales.id, 'requested' => 1)
  end

  it 'says when the daily round is the one reading' do
    learning_conversation(account, at: 1.day.ago, inbox: sales)
    Crm::Ai::DailyReadingJob.start!(account, 'self_learning')

    expect(ask('Analise as conversas recentes').content).to include('A rodada diária está lendo')
  end

  it 'lists the inboxes when the one named does not exist' do
    sales
    reply = ask('Analise as conversas da caixa 999999')

    expect(reply.content).to include('Não achei essa caixa').and include("[TESTE] Vendas (#{sales.id})")
  end

  it 'says why it cannot read: running or AI blocked' do
    learning_conversation(account, at: 1.day.ago, inbox: sales)
    allow(Crm::Ai::Client).to receive(:account_blocked_reason).and_return(:over_budget)
    expect(ask('Analise as conversas recentes')).to have_attributes(status: 'blocked', error_code: 'over_budget')

    Crm::Ai::SelfLearningRequest.start!(account, Crm::Ai::SelfLearningTargets.new(account))
    expect(ask('Analise as conversas recentes').content).to include('Já estou lendo conversas (0 de 1)')
  end

  it 'tells how it is going' do
    create(:crm_knowledge_suggestion, account: account)
    setting.update!(self_learning_schedule: 'on_demand')

    reply = ask('Curador, quantas sugestões pendentes?')

    expect(reply.content).to include('1 sugestão espera revisão').and include('só quando um administrador pede')
    expect(CrmAiBackgroundRun.count).to eq(0)
  end
end
