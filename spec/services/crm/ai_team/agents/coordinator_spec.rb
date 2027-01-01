require 'rails_helper'

RSpec.describe Crm::AiTeam::Agents::Coordinator do
  include ActiveJob::TestHelper
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:account_user) { admin.account_users.find_by(account: account) }
  let(:client) { instance_double(Crm::Ai::Client, blocked_reason: nil) }
  let!(:writer) { create(:crm_ai_agent, account: account, name: 'Redator', instructions: 'Escreve textos de venda.') }
  let(:thread) { CrmAiTeamThread.create!(account: account, user: admin) }
  let(:tasks) do
    [{ agent_id: writer.id, title: 'Texto da oferta', request: 'Escreva a oferta do mês.' },
     { agent_id: writer.id + 999, title: 'Sem agente', request: 'Nada' }]
  end

  before do
    allow(Crm::AiTeam).to receive(:provider_for).and_return(instance_double(Crm::Ai::AccountProvider))
    allow(Crm::AiTeam).to receive(:client).and_return(client)
  end

  def answer(content)
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: content, tool_calls: [], usage: nil))
  end

  def switch_on(**attributes)
    CrmAiTeamAgent.for(account, 'coordinator').update!(enabled: true, **attributes)
  end

  def ask(text = 'Monte o plano do mês')
    Crm::AiTeam::Central.new(account_user).ask(thread, text, agent_kind: 'coordinator')
  end

  it 'is off until an administrator switches it on, without calling the AI' do
    allow(client).to receive(:chat)

    message = ask

    expect(message).to have_attributes(status: 'blocked', error_code: 'agent_off')
    expect(client).not_to have_received(:chat)
    expect(CrmAiTeamAgent.for(account, 'coordinator')).to have_attributes(enabled: false, autonomy: 'suggest')
  end

  it 'proposes the tasks and hands them out only when approved', :aggregate_failures do
    switch_on
    answer({ reply: 'Plano pronto.', tasks: tasks }.to_json)

    message = ask

    expect(message.content).to include('Plano pronto.', 'Redator', 'Texto da oferta')
    expect(message.content).not_to include('Sem agente')
    expect(message.actions.pluck('type')).to eq(%w[approve list reject])
    expect(CrmAiDelivery.count).to eq(0)
    activity = CrmAiTeamActivity.last
    expect(activity).to have_attributes(agent_kind: 'coordinator', kind: 'proposal', status: 'proposed')

    expect { Crm::AiTeam::Decision.new(activity, account_user).approve! }
      .to have_enqueued_job(Crm::AiAgents::DeliveryJob)

    expect(CrmAiDelivery.sole).to have_attributes(agent_id: writer.id, agent_name: 'Redator', title: 'Texto da oferta',
                                                  status: 'queued', automatic: false, user_id: admin.id)
    expect(activity.reload.result).to include('link' => include('route' => 'crm_ai_deliveries'))
  end

  it 'reads the goal, the numbers and the team' do
    switch_on
    account.enable_features!('crm_funnels')
    CrmGoal.create!(account: account, metric: 'won_count', target: 10, period_start: Time.current.to_date)
    answer({ reply: 'Ok', tasks: [] }.to_json)

    ask

    expect(client).to have_received(:chat) do |system:, **|
      expect(system).to include('Deals won: 0 of a goal of 10', "agent_id #{writer.id}: Redator", '## Numbers of this month')
    end
  end

  it 'hands the tasks out at once when it acts alone, up to the daily cap' do
    switch_on(autonomy: 'auto')
    answer({ reply: 'Feito.', tasks: tasks.first(1) }.to_json)

    ask

    expect(CrmAiDelivery.sole).to have_attributes(automatic: true)
    expect(CrmAiTeamActivity.last).to have_attributes(kind: 'action', status: 'done')

    stub_const('CrmAiDelivery::MAX_AUTOMATIC_PER_DAY', 1)
    ask

    expect(CrmAiDelivery.count).to eq(1)
    expect(CrmAiTeamActivity.last).to have_attributes(kind: 'proposal', status: 'proposed')
  end

  it 'counts the action before the next request, also while the first one is not saved in the chat' do
    switch_on(autonomy: 'auto', daily_limit: 1)
    answer({ reply: 'Feito.', tasks: tasks.first(1) }.to_json)

    replies = Array.new(2) { described_class.new(account: account, user: admin).answer('Monte o plano do mês') }

    expect(replies.map(&:activity_kind)).to eq(%w[action proposal])
    expect(CrmAiDelivery.count).to eq(1)
    expect(CrmAiTeamActivity.sole).to have_attributes(agent_kind: 'coordinator', status: 'done', summary: 'Monte o plano do mês')
  end

  it 'keeps one line in the log for a plan handed out, tied to the chat' do
    switch_on(autonomy: 'auto')
    answer({ reply: 'Feito.', tasks: tasks.first(1) }.to_json)

    ask

    expect(CrmAiTeamActivity.sole).to have_attributes(kind: 'action', status: 'done', thread_id: thread.id, user_id: admin.id,
                                                      payload: include('action' => 'delegate'))
  end

  it 'takes a plain answer without tasks and refuses a broken one' do
    switch_on
    answer('Você fechou 3 negócios.')
    expect(ask).to have_attributes(status: 'ok', content: 'Você fechou 3 negócios.', actions: [])

    answer('{"reply": "cortad')
    expect(ask).to have_attributes(status: 'error', error_code: 'invalid_answer')
  end

  it 'is for administrators only' do
    switch_on
    attendant = create(:user, account: account, role: :agent)

    expect(Crm::AiTeam::Catalog.allowed?(attendant.account_users.find_by(account: account), 'coordinator')).to be(false)
  end
end
