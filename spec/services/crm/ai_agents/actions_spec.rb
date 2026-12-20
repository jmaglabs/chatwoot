require 'rails_helper'

RSpec.describe Crm::AiAgents::Actions do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:capabilities) { %w[handoff move_card open_case schedule_followup] }
  let(:agent) { create(:crm_ai_agent, account: account, name: 'Luna', capabilities: capabilities) }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account, name: 'Vendas') }
  let(:other_funnel) { create(:crm_funnel, :with_stages, account: account, name: 'Outro') }
  let(:actions) { described_class.new(agent: agent, conversation: conversation) }

  before { funnel.funnel_inboxes.create!(inbox: inbox) }

  def call(name, arguments)
    { id: "c-#{name}", name: name, arguments: arguments }
  end

  def stage(name, target = funnel)
    target.stages.find_by!(name: name)
  end

  def notes
    conversation.messages.where(private: true, sender: agent.agent_bot)
  end

  describe 'tools and prompt' do
    context 'with only handoff (the default)' do
      let(:capabilities) { ['handoff'] }

      it 'offers no action tool and no prompt section' do
        expect(actions.tools).to be_empty
        expect(actions.prompt_section).to be_nil
      end
    end

    it 'offers one tool per chosen capability and lists the ids the model may use' do
      flow = create(:crm_followup_flow, :active, account: account, name: 'Retomar', description: 'Cliente sumiu')
      create(:crm_followup_flow, account: account, name: 'Desligado')

      expect(actions.tool_names).to eq(%w[move_card open_case start_followup cancel_followup])
      section = actions.prompt_section
      expect(section).to include("stage id #{stage('Novo').id}: Vendas > Novo", 'closes the card as won',
                                 'This conversation has no card yet', 'No case is open',
                                 "follow-up id #{flow.id}: Retomar (Cliente sumiu)")
      expect(section).not_to include('Outro', 'Desligado')
    end

    it 'hides funnels of other inboxes but keeps the ones where the conversation already has a card' do
      create(:crm_task, funnel: other_funnel, stage: stage('Novo', other_funnel), conversation: conversation, title: 'Card')

      expect(actions.prompt_section).to include('Outro > Novo', 'Current cards: Outro > Novo')
    end

    it 'keeps the funnel of the current card even when the inbox has more funnels than the limit' do
      stub_const("#{described_class}::MAX_FUNNELS", 1)
      create(:crm_task, funnel: other_funnel, stage: stage('Novo', other_funnel), conversation: conversation, title: 'Card')

      expect(actions.prompt_section).to include('Outro > Novo')
      expect(actions.prompt_section).not_to include('Vendas > Novo')
    end
  end

  describe 'move_card' do
    it 'creates the card in the chosen stage as the agent bot and leaves a note' do
      actions.apply([call('move_card', { 'stage_id' => stage('Em andamento').id.to_s })])

      task = funnel.tasks.find_by!(conversation: conversation)
      expect(task.stage.name).to eq('Em andamento')
      expect(notes.last.content).to include('Luna', 'Vendas > Em andamento')
    end

    it 'moves an existing open card and refuses closed cards and stages of other funnels' do
      task = create(:crm_task, funnel: funnel, stage: stage('Novo'), conversation: conversation, title: 'Card')
      actions.apply([call('move_card', { 'stage_id' => stage('Em andamento').id })])
      expect(task.reload.stage.name).to eq('Em andamento')

      task.place!(stage('Ganho'))
      lines = described_class.new(agent: agent, conversation: conversation)
                             .apply([call('move_card', { 'stage_id' => stage('Novo').id }),
                                     call('move_card', { 'stage_id' => stage('Novo', other_funnel).id })])
      expect(task.reload.stage.name).to eq('Ganho')
      expect(lines).to eq(['Did not move the card to Vendas > Novo: the card is already closed.',
                           'Did not move the card: the stage is not in a funnel of this inbox.'])
    end

    it 'does nothing and writes no note when the card is already in that stage' do
      create(:crm_task, funnel: funnel, stage: stage('Novo'), conversation: conversation, title: 'Card')

      expect(actions.apply([call('move_card', { 'stage_id' => stage('Novo').id })])).to be_empty
      expect(notes).to be_empty
    end
  end

  describe 'open_case' do
    it 'opens one case per conversation, without a user' do
      actions.apply([call('open_case', { 'title' => 'Produto chegou quebrado', 'details' => 'Caixa amassada, tela trincada.' })])
      lines = actions.apply([call('open_case', { 'title' => 'Outro', 'details' => 'Mais um' })])

      expect(SupportCase.where(conversation: conversation).pluck(:title, :opened_by_id)).to eq([['Produto chegou quebrado', nil]])
      expect(lines).to eq(['Did not open a case: this conversation already has an open case.'])
      expect(described_class.new(agent: agent, conversation: conversation).prompt_section).to include('A case is already open')
    end

    it 'keeps the short question of the case, without personal data' do
      actions.apply([call('open_case', { 'title' => 'Frete', 'details' => 'Quer saber o frete.',
                                         'question' => 'Qual o frete para o CEP 01310-100, fone 11 98888-7777?' })])

      expect(SupportCase.last.pending_question).to eq('Qual o frete para o CEP ***, fone ***?')
    end

    it 'refuses a case without details' do
      expect(actions.apply([call('open_case', { 'title' => 'Sem detalhe', 'details' => ' ' })]))
        .to eq(['Did not open a case: title or details missing.'])
      expect(SupportCase.count).to eq(0)
    end
  end

  describe 'follow-ups' do
    let(:flow) { create(:crm_followup_flow, :active, account: account, name: 'Retomar') }

    it 'starts an active follow-up once and stops it' do
      actions.apply([call('start_followup', { 'flow_id' => flow.id })])
      run = CrmFollowupRun.find_by!(conversation: conversation, flow: flow)
      expect(run).to have_attributes(start_reason: 'ai_agent', started_by_id: nil)

      again = described_class.new(agent: agent, conversation: conversation)
      expect(again.prompt_section).to include('[running in this conversation]')
      expect(again.apply([call('start_followup', { 'flow_id' => flow.id })]))
        .to eq(['Did not start the follow-up "Retomar": it is already running here.'])

      expect(again.apply([call('cancel_followup', { 'flow_id' => flow.id.to_s })])).to eq(['Stopped the follow-up "Retomar".'])
      expect(run.reload).to have_attributes(status: 'cancelled', end_reason: 'cancelled_by_ai')
    end

    it 'never starts a follow-up that is off or from another account' do
      off = create(:crm_followup_flow, account: account)
      foreign = create(:crm_followup_flow, :active)

      lines = actions.apply([call('start_followup', { 'flow_id' => off.id }), call('start_followup', { 'flow_id' => foreign.id })])

      expect(CrmFollowupRun.count).to eq(0)
      expect(lines).to all(eq('Did not start a follow-up: it is off or does not exist.'))
    end
  end

  describe 'report events' do
    let(:flow) { create(:crm_followup_flow, :active, account: account, name: 'Retomar') }

    it 'records each action done, and nothing for refused ones' do
      actions.apply([call('move_card', { 'stage_id' => stage('Em andamento').id }),
                     call('open_case', { 'title' => 'Troca', 'details' => 'Tamanho errado.' }),
                     call('start_followup', { 'flow_id' => flow.id })])
      again = described_class.new(agent: agent, conversation: conversation)
      again.apply([call('open_case', { 'title' => 'Outro', 'details' => 'Mais um' }),
                   call('start_followup', { 'flow_id' => flow.id }),
                   call('cancel_followup', { 'flow_id' => flow.id })])

      events = CrmAiActionEvent.order(:id)
      expect(events.pluck(:action)).to eq(%w[move_card open_case start_followup cancel_followup])
      expect(events.pluck(:account_id, :conversation_id, :crm_ai_agent_id).uniq).to eq([[account.id, conversation.id, agent.id]])
    end

    it 'still applies the action when the event cannot be saved' do
      allow(CrmAiActionEvent).to receive(:create!).and_raise(ActiveRecord::StatementInvalid)

      actions.apply([call('open_case', { 'title' => 'Troca', 'details' => 'Tamanho errado.' })])

      expect(SupportCase.where(conversation: conversation).count).to eq(1)
    end
  end

  it 'ignores tools of capabilities the agent does not have, repeated calls and calls over the limit' do
    agent.update!(capabilities: %w[handoff open_case])
    case_call = call('open_case', { 'title' => 'Quebrado', 'details' => 'Chegou quebrado' })
    calls = [call('move_card', { 'stage_id' => stage('Novo').id }), case_call, case_call, call('handoff', {})]

    lines = described_class.new(agent: agent, conversation: conversation).apply(calls)

    expect(lines).to eq(['Opened the case "Quebrado".'])
    expect(CrmTask.count).to eq(0)
    expect(notes.count).to eq(1)
  end

  it 'writes the note in the account language' do
    account.update!(locale: 'pt_BR')

    actions.apply([call('move_card', { 'stage_id' => stage('Novo').id })])

    expect(notes.last.content).to eq("O agente de IA Luna agiu nesta conversa:\n- Moveu o card para Vendas > Novo.")
  end

  it 'still writes the note of the actions already done when a later one fails unexpectedly' do
    allow(SupportCase).to receive(:create!).and_raise(ActiveRecord::ConnectionTimeoutError)
    calls = [call('move_card', { 'stage_id' => stage('Novo').id }), call('open_case', { 'title' => 'X', 'details' => 'Y' })]

    expect { actions.apply(calls) }.to raise_error(ActiveRecord::ConnectionTimeoutError)
    expect(notes.last.content).to include('Vendas > Novo')
  end

  describe 'add_to_case' do
    let(:support_case) { SupportCase.create!(conversation: conversation, title: 'Preço do atacado', details: 'Confirmar o preço') }

    it 'is offered only while a case is open and takes notes' do
      expect(actions.tool_names).not_to include('add_to_case')

      support_case
      fresh = described_class.new(agent: agent, conversation: conversation)
      expect(fresh.tool_names).to include('add_to_case')
      expect(fresh.prompt_section).to include('call add_to_case')

      lines = fresh.apply([call('add_to_case', { 'note' => 'Quer saber também o frete para Recife' })])
      expect(lines).to eq(['Wrote the new request of the customer in the case "Preço do atacado".'])
      expect(support_case.reload.attention).to eq(SupportCase::CUSTOMER_ADDED)
      expect(support_case.events.last.content).to eq('Quer saber também o frete para Recife')
    end

    it 'refuses a blank note and leaves a case whose answer is on its way' do
      support_case
      fresh = described_class.new(agent: agent, conversation: conversation)
      expect(fresh.apply([call('add_to_case', { 'note' => ' ' })])).to eq(['Did not write in the case: the request of the customer is missing.'])

      support_case.update!(waiting_on: SupportCase::WAITING_DELIVERY)
      fresh = described_class.new(agent: agent, conversation: conversation)
      expect(fresh.tool_names).not_to include('add_to_case')
      expect(fresh.prompt_section).to include('the team answer is on its way')
      expect(fresh.apply([call('add_to_case', { 'note' => 'Oi' })])).to eq([])
      expect(support_case.events.where(kind: 'customer_added')).to be_empty
    end

    it 'is not offered without the open_case capability' do
      agent.update!(capabilities: ['handoff'])
      support_case

      expect(described_class.new(agent: agent, conversation: conversation).tool_names).not_to include('add_to_case')
    end
  end

  describe 'case_tool?' do
    it 'tells the prompt to send to the team what it must confirm' do
      expect(actions.case_tool?).to be(true)
      expect(actions.prompt_section).to include('would say that you will check, confirm or ask the team')

      agent.update!(capabilities: ['handoff'])
      expect(described_class.new(agent: agent, conversation: conversation).case_tool?).to be(false)
    end
  end
end
