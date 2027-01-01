require 'rails_helper'

# The AI is a double: no paid call, nothing sent to customers.
RSpec.describe Crm::AiTeam::Agents::Builder do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:inbox) { create(:inbox, account: account, name: '[TESTE] WhatsApp Loja') }
  let(:week) { [nil] + Array.new(5) { { 'start' => '09:00', 'end' => '18:00' } } + [nil] }
  let(:new_agent) do
    { mode: 'create', summary: 'Tira dúvidas de preço e passa para o time de vendas.',
      agent: { name: '[TESTE] Preços', instructions: "Você é o atendente de preços.\nSeja cordial e breve.",
               routing_description: 'Perguntas sobre preço', capabilities: %w[move_card web_search], provider: 'openai',
               model: 'gpt-6-luna', schedule: week, inbox_ids: [inbox.id], tool_choices: { 'x' => true }, web_search: true } }
  end

  def ai_says(*answers)
    allow(client).to receive(:chat).and_return(*answers.map { |answer| Crm::Ai::Result.success(content: answer.to_json, usage: nil) })
  end

  def answer(text, user: admin)
    described_class.new(account: account, user: user).answer(text, history: [])
  end

  def account_user(user)
    user.account_users.find_by(account: account)
  end

  # The proposal as the Registro de atividades keeps it (the Central saves it the same way).
  def logged(reply, user: admin)
    CrmAiTeamActivity.create!(account: account, agent_kind: 'builder', kind: reply.activity_kind, status: reply.activity_status,
                              user: user, summary: 'Pedido', payload: reply.payload, result: reply.result).reload
  end

  def approve(activity, user: admin)
    Crm::AiTeam::Decision.new(activity, account_user(user)).approve!
  end

  before do
    create(:crm_ai_provider_key, account: account)
    allow(Crm::AiTeam).to receive_messages(client: client, provider_for: instance_double(Crm::Ai::AccountProvider))
    allow(client).to receive(:blocked_reason).and_return(nil)
  end

  it 'asks what is missing, changing nothing' do
    ai_says({ mode: 'ask', question: 'Com que tom o agente deve falar?' })

    reply = answer('Quero um agente para o atendimento')

    expect(reply).to have_attributes(status: 'ok', content: 'Com que tom o agente deve falar?', activity_kind: nil)
    expect(CrmAiAgent.count).to eq(0)
  end

  it 'tells the AI what the account has, never the keys' do
    inbox
    ai_says({ mode: 'ask', question: 'Qual o tom?' })

    answer('Crie um agente de vendas')

    expect(client).to have_received(:chat).with(hash_including(system: include('[TESTE] WhatsApp Loja'), max_tokens: described_class::MAX_TOKENS))
    expect(client).not_to have_received(:chat).with(hash_including(system: include('fixture-provider-key')))
  end

  describe 'creating' do
    it 'proposes a full agent and creates nothing before the approval' do
      inbox
      ai_says(new_agent)

      reply = answer('Crie um agente para tirar dúvidas de preço')

      expect(reply).to have_attributes(status: 'ok', activity_kind: 'proposal', activity_status: 'proposed')
      expect(reply.actions.pluck(:type)).to eq(%w[approve changes reject])
      expect(reply.payload).to include(inbox_ids: [inbox.id],
                                       config: include('name' => '[TESTE] Preços', 'capabilities' => %w[move_card handoff], 'provider' => 'openai'))
      expect(reply.payload[:config].keys).not_to include('tool_choices', 'web_search', 'inbox_ids')
      expect(reply.content).to include('\\[TESTE\\] Preços', '\\[TESTE\\] WhatsApp Loja', I18n.t('crm_ai_team.builder.create.rules'))
      expect(reply.actions.second[:items].pluck('field')).to include('name', 'instructions', 'capabilities', 'schedule')
      expect(CrmAiAgent.count).to eq(0)
    end

    it 'creates the agent turned off and without inboxes on approval, with its first version' do
      inbox
      ai_says(new_agent)
      activity = logged(answer('Crie um agente para tirar dúvidas de preço'))

      approve(activity)

      created = CrmAiAgent.find_by!(account: account, name: '[TESTE] Preços')
      expect(created).to have_attributes(enabled: false, instructions: "Você é o atendente de preços.\nSeja cordial e breve.")
      expect(created.inboxes).to be_empty
      expect(created.versions.pluck(:source)).to eq(['created'])
      expect(activity.reload).to have_attributes(status: 'approved', decided_by: admin)
      expect(activity.result).to include('agent_id' => created.id,
                                         'link' => include('route' => 'crm_ai_agents_edit', 'params' => { 'agentId' => created.id }))
    end

    it 'fills the provider of a new agent with one that has a key' do
      ai_says({ mode: 'create', agent: { name: '[TESTE] Sem provedor', provider: 'anthropic', model: 'claude-haiku-4-5' } })

      reply = answer('Crie um agente simples')

      expect(reply.payload[:config]).to include('provider' => 'openai', 'model' => Crm::Ai::AccountProvider.default_model_for('openai'))
    end

    it 'keeps the proposal waiting when the account reached the limit of agents' do
      ai_says(new_agent)
      activity = logged(answer('Crie um agente para tirar dúvidas de preço'))
      stub_const('Crm::AiTeam::Agents::Builder::MAX_AGENTS', 0)

      expect { approve(activity) }.to raise_error(Crm::AiTeam::Decision::Failed)
      expect(activity.reload.status).to eq('proposed')
      expect(CrmAiAgent.count).to eq(0)
    end
  end

  describe 'adjusting' do
    let!(:sales) { create(:crm_ai_agent, account: account, name: '[TESTE] Vendas', instructions: "Linha A\nLinha B") }
    let(:changes) { { mode: 'adjust', agent_id: sales.id, summary: 'Mais formal.', changes: { instructions: "Linha A\nLinha C" } } }

    before { create(:crm_ai_agent, account: account, name: '[TESTE] Suporte') }

    it 'proposes the change before and after, leaving the agent as it is' do
      ai_says(changes)

      reply = answer('Ajuste o agente [TESTE] Vendas para ser mais formal')

      expect(reply).to have_attributes(activity_kind: 'proposal', activity_status: 'proposed')
      expect(reply.payload).to include(action: 'adjust', agent_id: sales.id, changes: { 'instructions' => "Linha A\nLinha C" })
      expect(reply.actions.pluck(:type)).to eq(%w[approve changes link reject])
      lines = reply.actions.second[:items].first['lines']
      expect(lines).to eq([{ 'op' => 'same', 'text' => 'Linha A' }, { 'op' => 'removed', 'text' => 'Linha B' },
                           { 'op' => 'added', 'text' => 'Linha C' }])
      expect(sales.reload).to have_attributes(instructions: "Linha A\nLinha B", draft: be_blank)
      expect(client).to have_received(:chat).once
    end

    it 'saves the approved change in the draft, never in the active version' do
      ai_says(changes)
      activity = logged(answer('Ajuste o agente [TESTE] Vendas para ser mais formal'))

      approve(activity)

      sales.reload
      expect(sales.instructions).to eq("Linha A\nLinha B")
      expect(sales.draft).to include('instructions' => "Linha A\nLinha C")
      expect(activity.reload).to have_attributes(status: 'approved')
    end

    it 'keeps the proposal waiting when somebody changed the agent after it' do
      ai_says(changes)
      activity = logged(answer('Ajuste o agente [TESTE] Vendas para ser mais formal'))
      Crm::AiAgents::Versions.new(sales, user: admin).save_draft!('instructions' => 'Outra pessoa mudou')

      expect { approve(activity) }.to raise_error(Crm::AiTeam::Decision::Failed, I18n.t('crm_ai_team.builder.approval.failed.outdated'))
      expect(activity.reload.status).to eq('proposed')
      expect(sales.reload.draft).to include('instructions' => 'Outra pessoa mudou')
    end

    it 'reads the agent the AI chose when the request did not name one' do
      ai_says(changes, changes)

      reply = answer('Deixe o agente mais formal')

      expect(reply.payload).to include(agent_id: sales.id)
      expect(client).to have_received(:chat).twice
      expect(client).to have_received(:chat).with(hash_including(system: include('Linha B'))).once
    end

    it 'saves the draft alone on "Age com limite", within the limits, and never publishes' do
      CrmAiTeamAgent.create!(account: account, kind: 'builder', autonomy: 'limited', business_hours_only: false, daily_limit: 1)
      ai_says(changes, changes.merge(changes: { instructions: "Linha A\nLinha D" }))

      first = answer('Ajuste o agente [TESTE] Vendas para ser mais formal')

      expect(first).to have_attributes(activity_kind: 'action', activity_status: 'done')
      expect(first.activity).to be_persisted
      expect(sales.reload.draft).to include('instructions' => "Linha A\nLinha C")
      expect(sales.instructions).to eq("Linha A\nLinha B")

      second = answer('Ajuste o agente [TESTE] Vendas para ser mais formal')
      expect(second).to have_attributes(activity_kind: 'proposal', activity_status: 'proposed')
    end

    it 'logs a draft saved alone once, with the chat it came from' do
      CrmAiTeamAgent.create!(account: account, kind: 'builder', autonomy: 'limited', business_hours_only: false)
      ai_says(changes)
      thread = CrmAiTeamThread.create!(account: account, user: admin)

      Crm::AiTeam::Central.new(account_user(admin)).ask(thread, 'Ajuste o agente [TESTE] Vendas', agent_kind: 'builder')

      expect(CrmAiTeamActivity.where(account: account, agent_kind: 'builder').sole)
        .to have_attributes(kind: 'action', status: 'done', thread_id: thread.id, summary: 'Ajuste o agente [TESTE] Vendas')
    end

    it 'says when nothing changes' do
      ai_says({ mode: 'adjust', agent_id: sales.id, changes: { instructions: "Linha A\nLinha B" } })

      reply = answer('Ajuste o agente [TESTE] Vendas')

      expect(reply.content).to eq(I18n.t('crm_ai_team.builder.adjust.nothing', name: '\\[TESTE\\] Vendas'))
      expect(reply.activity_kind).to be_nil
    end
  end

  describe 'limits' do
    it 'never goes past "Age com limite"' do
      agent = CrmAiTeamAgent.new(account: account, kind: 'builder', autonomy: 'auto')

      expect(agent).not_to be_valid
      expect(agent.errors.full_messages).to include(I18n.t('crm_ai_team.errors.autonomy_not_allowed'))
      expect(Crm::AiTeam::Catalog.autonomies('builder')).to eq(%w[suggest limited])
    end

    it 'is asked by administrators and roles with the Agentes de IA permission' do
      agent = create(:user, account: account, role: :agent)
      expect(Crm::AiTeam::Catalog.allowed?(account_user(agent), 'builder')).to be(false)

      role = create(:custom_role, account: account, permissions: %w[conversation_manage ai_agent_manage])
      account_user(agent).update!(custom_role: role)
      expect(Crm::AiTeam::Catalog.allowed?(account_user(agent).reload, 'builder')).to be(true)
    end

    it 'does not approve for somebody who lost the Agentes de IA permission' do
      agent = create(:user, account: account, role: :agent)
      role = create(:custom_role, account: account, permissions: %w[conversation_manage ai_agent_manage])
      account_user(agent).update!(custom_role: role)
      ai_says(new_agent)
      activity = logged(answer('Crie um agente para tirar dúvidas de preço', user: agent), user: agent)

      role.update!(permissions: %w[conversation_manage])

      expect { approve(activity, user: agent) }.to raise_error(Crm::AiTeam::Decision::NotAllowed)
      expect(CrmAiAgent.count).to eq(0)
    end

    it 'explains when the AI of the account cannot run' do
      allow(Crm::AiTeam).to receive(:provider_for).and_return(nil)

      reply = answer('Crie um agente de vendas')

      expect(reply).to have_attributes(status: 'blocked', error_code: 'provider_missing',
                                       content: I18n.t('crm_ai_team.builder.blocked.provider_missing'))
    end

    it 'reports an answer of the AI it cannot read' do
      allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: 'Claro! Vou criar.', usage: nil))

      expect(answer('Crie um agente de vendas')).to have_attributes(status: 'error', error_code: 'invalid_answer')
    end
  end

  it 'is picked by the Central for creating or adjusting an agent and links the decision buttons' do
    ai_says(new_agent)
    thread = CrmAiTeamThread.create!(account: account, user: admin)

    message = Crm::AiTeam::Central.new(account_user(admin)).ask(thread, 'Crie um agente para tirar dúvidas de preço')

    activity = CrmAiTeamActivity.last
    expect(message).to have_attributes(agent_kind: 'builder', status: 'ok')
    expect(activity).to have_attributes(agent_kind: 'builder', kind: 'proposal', status: 'proposed')
    expect(message.actions.filter_map { |action| action['activity_id'] }).to eq([activity.id, activity.id])
  end
end
