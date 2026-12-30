require 'rails_helper'

# The trail of each turn (CrmAiRun), written by the responder and by the
# answers of the team in a case.
RSpec.describe Crm::AiAgents::RunRecorder do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: nil) }
  let(:person) { create(:user, account: account, role: :agent) }
  let!(:agent) do
    create(:crm_ai_agent, account: account, name: 'Luna').tap { |item| item.crm_ai_agent_inboxes.create!(inbox: inbox) }
  end
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:usage) { create(:crm_ai_usage, account: account, input_tokens: 900, output_tokens: 80, cost_cents: 0.25) }

  before { allow(Crm::Ai::Client).to receive(:new).and_return(client) }

  def customer_says(text)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                     sender: conversation.contact, content: text)
  end

  def success(content, tool_calls: [])
    Crm::Ai::Result.success(content: content, tool_calls: tool_calls, usage: usage)
  end

  def respond(message)
    perform_enqueued_jobs(only: Crm::OutboundDeliveryJob) { Crm::AiAgents::Responder.new(message).perform }
  end

  def delivery(run)
    Crm::AiAgents::RunDeliveries.new([run]).for(run)
  end

  def step_types(run)
    run.steps.pluck('type')
  end

  it 'keeps what was read, the call with its cost and the answer, never a text of the conversation' do
    create(:crm_knowledge_item, account: account, title: 'Frete', content: 'Frete grátis.')
    create(:crm_company_memory, account: account)
    message = customer_says('Quanto é o frete para o Centro?')
    allow(client).to receive(:chat).and_return(success('É grátis para você.'))

    respond(message)

    run = CrmAiRun.last
    expect(run).to have_attributes(account: account, conversation: conversation, crm_ai_agent: agent, kind: 'message', source_id: message.id,
                                   outcome: 'replied', problem: nil, input_tokens: 900, output_tokens: 80, cost_cents: 0.25)
    expect(run.finished_at).to be_present
    expect(run.steps).to match([{ 'type' => 'context', 'agent' => 'Luna', 'messages' => 1, 'articles' => 1, 'files' => 0, 'notes' => 0,
                                  'conversations' => 0, 'company' => 1 },
                                hash_including('type' => 'model', 'agent' => 'Luna', 'model' => 'gpt-6-luna', 'cost_cents' => 0.25),
                                { 'type' => 'reply', 'agent' => 'Luna' }])
    expect(run.steps.to_json).not_to match(/frete|grátis/i)
    expect(delivery(run)).to include(status: 'sent')
    expect(CrmAiRun.with_failure).to be_empty
  end

  it 'leaves no run when the AI has nothing to do' do
    conversation.update!(assignee: person)
    allow(client).to receive(:chat)

    expect { respond(customer_says('Oi')) }.not_to change(CrmAiRun, :count)
  end

  it 'says why the AI could not answer' do
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('timeout', usage: nil))
    respond(customer_says('Oi'))
    expect(CrmAiRun.last).to have_attributes(outcome: 'handoff', problem: 'timeout', ending_reason: 'ai_unavailable')

    CrmAiHandoff.last.release!
    allow(client).to receive(:chat).and_return(success(' '))
    respond(customer_says('Oi?'))
    expect(CrmAiRun.last).to have_attributes(outcome: 'handoff', problem: 'empty_reply')
    expect(CrmAiRun.with_failure.count).to eq(2)
  end

  it 'records a handoff asked by the customer as a normal end' do
    call = { id: 'c1', name: 'handoff', arguments: { 'reason' => 'customer_asked', 'summary' => 'Segredo do cliente' } }
    allow(client).to receive(:chat).and_return(success('Ok', tool_calls: [call]))

    respond(customer_says('Quero uma pessoa'))

    run = CrmAiRun.last
    expect(run).to have_attributes(outcome: 'handoff', problem: nil, ending_reason: 'customer_asked')
    expect(run.steps.to_json).not_to include('Segredo')
    expect(CrmAiRun.with_failure).to be_empty
  end

  it 'records a robot that repeats itself without a model call, and never its text' do
    allow(client).to receive(:chat).and_return(success('Oi!'))
    4.times { respond(customer_says('Digite 1 para vendas ou 2 para suporte')) }

    expect(client).to have_received(:chat).exactly(3).times
    expect(CrmAiRun.last).to have_attributes(outcome: 'handoff', problem: nil, ending_reason: 'possible_bot', cost_cents: 0)
    expect(step_types(CrmAiRun.last)).to eq(['handoff'])
    expect(CrmAiRun.last.steps.to_json).not_to include('Digite')
  end

  it 'follows the message through a transfer and adds both calls' do
    sales = create(:crm_ai_agent, account: account, name: 'Vendas', routing_description: 'Compras')
    agent.update!(role: 'triage')
    agent.routes.create!(target_agent: sales)
    call = { id: 'c1', name: 'transfer_to_agent', arguments: { 'agent_id' => sales.id, 'summary' => 'Quer comprar' } }
    allow(client).to receive(:chat).and_return(success('', tool_calls: [call]), success('Vamos lá!'))

    respond(customer_says('Quero comprar'))

    run = CrmAiRun.last
    expect(step_types(run)).to eq(%w[context model transfer context model reply])
    expect(run.steps[2]).to include('agent' => 'Luna', 'to' => 'Vendas')
    expect(run).to have_attributes(crm_ai_agent: sales, input_tokens: 1_800, cost_cents: 0.5)
  end

  it 'keeps the actions with the stage, done or refused' do
    funnel = create(:crm_funnel, :with_stages, account: account, name: 'Funil')
    funnel.funnel_inboxes.create!(inbox: inbox)
    agent.update!(capabilities: %w[handoff move_card open_case])
    stage = funnel.stages.find_by!(name: 'Em andamento')
    calls = [{ id: 'c1', name: 'move_card', arguments: { 'stage_id' => stage.id } },
             { id: 'c2', name: 'move_card', arguments: { 'stage_id' => 0 } },
             { id: 'c3', name: 'open_case', arguments: { 'title' => 'CPF do cliente', 'details' => 'Detalhe' } }]
    allow(client).to receive(:chat).and_return(success('Certo.', tool_calls: calls))

    respond(customer_says('Quero fechar'))

    actions = CrmAiRun.last.steps.select { |step| step['type'] == 'action' }
    expect(actions.pluck('action', 'result', 'detail')).to eq([['move_card', 'card_moved', 'Funil > Em andamento'],
                                                               ['move_card', 'stage_unavailable', nil], ['open_case', 'case_opened', nil]])
    expect(CrmAiRun.last.steps.to_json).not_to include('CPF')
  end

  describe 'an answer that was not needed any more' do
    it 'says a person took over, even when the provider failed' do
      allow(client).to receive(:chat) do
        conversation.update!(assignee: person)
        Crm::Ai::Result.failure('timeout', usage: nil)
      end
      respond(customer_says('Oi'))

      expect(CrmAiRun.last).to have_attributes(outcome: 'not_used', problem: nil, ending_reason: 'human_took_over')
    end

    it 'says the customer wrote again' do
      allow(client).to receive(:chat) do
        customer_says('Mais uma coisa')
        success('Oi')
      end
      respond(customer_says('Oi'))

      expect(CrmAiRun.last).to have_attributes(outcome: 'not_used', ending_reason: 'newer_message')
    end

    it 'says the AI was turned off when no agent is left' do
      allow(client).to receive(:chat) do
        agent.crm_ai_agent_inboxes.destroy_all
        success('Oi')
      end
      respond(customer_says('Oi'))

      expect(CrmAiRun.last).to have_attributes(outcome: 'not_used', problem: nil, ending_reason: 'ai_turned_off')
    end

    it 'is a failure when the agent changed and nobody went on' do
      other = create(:crm_ai_agent, account: account, name: 'Sol', routing_description: 'Compras')
      agent.update!(role: 'triage')
      agent.routes.create!(target_agent: other)
      allow(client).to receive(:chat) do
        CrmAiConversationAgent.assign!(conversation, other, from: agent)
        success('Oi')
      end
      respond(customer_says('Oi'))

      expect(CrmAiRun.last).to have_attributes(outcome: 'not_sent', problem: 'agent_changed')
      expect(CrmAiRun.with_failure.count).to eq(1)
    end

    it 'follows the agent that went on after the first one was turned off' do
      other = create(:crm_ai_agent, account: account, name: 'Sol')
      other.crm_ai_agent_inboxes.create!(inbox: inbox)
      allow(client).to receive(:chat) do
        agent.update!(enabled: false)
        success('Oi')
      end
      respond(customer_says('Oi'))

      run = CrmAiRun.last
      expect(run).to have_attributes(outcome: 'replied', problem: nil, crm_ai_agent: other)
      expect(step_types(run)).to eq(%w[context model not_used context model reply])
    end
  end

  describe 'when something breaks' do
    it 'keeps the internal error and lets it go on to the job' do
      allow(client).to receive(:chat).and_raise(ArgumentError, 'boom')

      message = customer_says('Oi')

      expect { Crm::AiAgents::Responder.new(message).perform }.to raise_error(ArgumentError)
      expect(CrmAiRun.last).to have_attributes(outcome: 'not_sent', problem: 'internal_error')
    end

    it 'says it was interrupted when the worker is told to stop, at once' do
      allow(client).to receive(:chat).and_raise(Sidekiq::Shutdown)

      message = customer_says('Oi')

      expect { Crm::AiAgents::Responder.new(message).perform }.to raise_error(Sidekiq::Shutdown)
      expect(CrmAiRun.last).to have_attributes(outcome: 'not_sent', problem: 'interrupted', current_problem: 'interrupted')
      expect(CrmAiRun.with_failure.count).to eq(1)
    end

    it 'does not say it answered when the answer could not be written' do
      allow(client).to receive(:chat).and_return(success('Oi!'))
      allow(Crm::Outbound).to receive(:enqueue).and_raise(ActiveRecord::StatementInvalid)
      message = customer_says('Oi')

      expect { Crm::AiAgents::Responder.new(message).perform }.to raise_error(ActiveRecord::StatementInvalid)
      expect(CrmAiRun.last).to have_attributes(outcome: 'not_sent', problem: 'internal_error')
      expect(step_types(CrmAiRun.last)).to eq(%w[context model])
    end

    it 'does not say it passed to the team when the handoff could not be written' do
      allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('timeout', usage: nil))
      allow(CrmAiHandoff).to receive(:create!).and_raise(ActiveRecord::StatementInvalid)
      message = customer_says('Oi')

      expect { Crm::AiAgents::Responder.new(message).perform }.to raise_error(ActiveRecord::StatementInvalid)
      expect(CrmAiRun.last).to have_attributes(outcome: 'not_sent', problem: 'internal_error')
    end

    it 'answers the customer even when the run cannot be saved' do
      allow(CrmAiRun).to receive(:create!).and_raise(ActiveRecord::StatementInvalid)
      allow(client).to receive(:chat).and_return(success('Oi!'))

      respond(customer_says('Oi'))

      expect(conversation.messages.outgoing.where(private: false).pluck(:content)).to eq(['Oi!'])
    end

    it 'shows a run whose worker died as interrupted, but not one still working' do
      dead = create(:crm_ai_run, conversation: conversation, outcome: 'running', created_at: 11.minutes.ago)
      working = create(:crm_ai_run, conversation: conversation, outcome: 'running')

      expect(dead.current_problem).to eq('interrupted')
      expect(working.current_problem).to be_nil
      expect(CrmAiRun.with_failure).to eq([dead])
    end
  end

  describe 'what happened to the answer' do
    let(:run) { create(:crm_ai_run, conversation: conversation, crm_ai_agent: agent) }

    def bubble(status, error_code: nil, message: nil)
      CrmOutboundMessage.create!(account: account, inbox: inbox, conversation: conversation, content: 'Oi', source_type: 'ai_agent',
                                 source_id: run.source_id, status: status, error_code: error_code, message: message,
                                 scheduled_at: Time.current, sent_at: (Time.current if status == :sent))
    end

    # The list filter (SQL) and the mark of each row (Ruby) must agree.
    def failed?
      mark = Crm::AiAgents::RunDeliveries.new([run]).failed?(run)
      expect(CrmAiRun.with_failure.exists?(run.id)).to be(mark)
      mark
    end

    it 'is a failure when the channel refused the message' do
      refused = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, status: :failed,
                                 content_attributes: { external_error: '131047' })
      bubble(:sent, message: refused)

      expect(delivery(run)).to eq(status: 'not_sent', reason: 'channel_rejected', channel_error: '131047')
      expect(failed?).to be(true)
    end

    it 'is a failure when the queue could not send it' do
      bubble(:skipped, error_code: 'messaging_window_closed')

      expect(delivery(run)).to eq(status: 'not_sent', reason: 'messaging_window_closed')
      expect(failed?).to be(true)
    end

    it 'is partial when only some bubbles arrived' do
      bubble(:sent, message: create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing))
      bubble(:skipped, error_code: 'contact_blocked')

      expect(delivery(run)).to eq(status: 'partial', reason: 'contact_blocked')
      expect(failed?).to be(true)
    end

    it 'is not a failure when a person took over before it went out' do
      bubble(:skipped, error_code: 'human_took_over')

      expect(delivery(run)).to eq(status: 'not_sent', reason: 'human_took_over')
      expect(failed?).to be(false)
    end

    it 'waits while the answer is in the queue, and ignores the answers of other messages' do
      bubble(:queued)
      create(:crm_ai_run, conversation: conversation, source_id: run.source_id + 1)

      expect(delivery(run)).to include(status: 'queued')
      expect(failed?).to be(false)
    end

    it 'is partial as soon as one bubble is lost, with the others still in the queue' do
      bubble(:queued)
      bubble(:skipped, error_code: 'contact_blocked')

      expect(delivery(run)).to eq(status: 'partial', reason: 'contact_blocked')
      expect(failed?).to be(true)
    end

    it 'still waits in the queue when the bubble left behind was expected' do
      bubble(:queued)
      bubble(:skipped, error_code: 'human_took_over')

      expect(delivery(run)).to include(status: 'queued')
      expect(failed?).to be(false)
    end
  end

  describe 'the answer of the team in a case' do
    let(:support_case) { SupportCase.create!(conversation: conversation, title: 'Nota fiscal', details: 'Pediu a segunda via') }

    before { customer_says('Preciso da segunda via') }

    def team_answers
      Crm::SupportCases::Reply.new(support_case: support_case, user: person, outcome: 'done', content: 'Emitida.').perform
      yield if block_given?
      3.times { perform_enqueued_jobs(only: [Crm::SupportCases::ReplyJob, Crm::OutboundDeliveryJob]) }
    end

    it 'has a run of its own, with what happened to the message' do
      allow(client).to receive(:chat).and_return(success('Sua segunda via foi emitida.'))
      team_answers

      run = CrmAiRun.last
      expect(run).to have_attributes(kind: 'case_reply', outcome: 'replied', problem: nil, crm_ai_agent: agent, input_tokens: 900)
      expect(step_types(run)).to eq(%w[context model reply])
      expect(delivery(run)).to include(status: 'sent')
    end

    it 'says why the AI wrote nothing' do
      allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('unauthorized', usage: nil))
      team_answers

      expect(CrmAiRun.last).to have_attributes(kind: 'case_reply', outcome: 'not_sent', problem: 'unauthorized')
    end

    it 'does not call it a failure when a person took the conversation' do
      allow(client).to receive(:chat)
      team_answers { conversation.update!(assignee: person) }

      expect(CrmAiRun.last).to have_attributes(outcome: 'not_used', problem: nil, ending_reason: 'human_took_over')
      expect(client).not_to have_received(:chat)
    end
  end

  it 'has a text on the runs screen for everything an action can report' do
    results = I18n.t('crm_ai_agents.actions', locale: :en).keys.map(&:to_s) - ['note']
    %w[en pt_BR].each do |locale|
      file = Rails.root.join("app/javascript/dashboard/i18n/locale/#{locale}/crmAiRuns.json")
      expect(JSON.parse(file.read).dig('CRM_AI_RUNS', 'ACTIONS').keys.map(&:downcase)).to match_array(results)
    end
  end
end
