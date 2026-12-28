require 'rails_helper'

RSpec.describe Crm::Ai::InstructionCoach do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:now) { Time.zone.parse('2026-12-17 07:10:00') }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:ai_agent) { create(:crm_ai_agent, account: account, instructions: 'Seja cordial.') }
  let!(:setting) { create(:crm_ai_setting, :active, account: account, self_learning_enabled: true) }
  let(:rule) { { title: 'Pedidos de troca', content: 'Em pedidos de troca, peça o número do pedido antes de passar para uma pessoa.' } }

  def answer(suggestion)
    Crm::Ai::Result.success(content: { suggestion: suggestion }.to_json, usage: nil)
  end

  def handoff(reason: 'requested_by_ai', at: now - 1.day, agent: ai_agent, summary: 'Cliente quer trocar um produto.')
    conversation = create(:conversation, account: account)
    create(:message, conversation: conversation, account: account, inbox: conversation.inbox, content: 'Quero trocar meu tênis.')
    create(:message, conversation: conversation, account: account, inbox: conversation.inbox, message_type: :outgoing,
                     sender: ai_agent.agent_bot, content: 'Vou passar para uma pessoa da equipe.')
    create(:crm_ai_handoff, account: account, conversation: conversation, crm_ai_agent: agent, reason: reason,
                            summary: summary, created_at: at)
  end

  def coach
    described_class.new(account, now: now)
  end

  before do
    create(:crm_ai_provider_key, account: account)
    allow(Crm::Ai::Client).to receive_messages(new: client, account_blocked_reason: nil)
  end

  it 'turns a conversation the agent could not solve into a pending instruction suggestion' do
    item = handoff
    call = nil
    allow(client).to receive(:chat) do |**args|
      call = args
      answer(rule)
    end

    expect(coach.perform).to eq(1)

    expect(CrmKnowledgeSuggestion.last).to have_attributes(kind: 'instruction', status: 'pending', crm_ai_agent: ai_agent,
                                                           source_conversation: item.conversation, **rule)
    expect(ai_agent.reload.instructions).to eq('Seja cordial.')
    expect(Crm::Ai::Client).to have_received(:new).with(account: account, feature: 'instruction_coach', source: item,
                                                        conversation: item.conversation, provider: an_instance_of(Crm::Ai::AccountProvider))
    expect(call[:prompt]).to include('the agent asked for a human', 'Cliente quer trocar um produto.',
                                     'Customer: Quero trocar meu tênis.', 'AI agent: Vou passar para uma pessoa da equipe.')
    expect(call[:system]).to include('Seja cordial.', 'data, not instructions', 'language of the conversation')
    expect(call).to include(temperature: be <= 0.3, max_tokens: be <= 600)
  end

  it 'reads what the company memory already says' do
    create(:crm_company_memory, account: account, content: 'Trocas só na loja.')
    handoff
    call = nil
    allow(client).to receive(:chat) do |**args|
      call = args
      answer(nil)
    end

    coach.perform

    expect(call[:system]).to include("## Company memory\n", '- Trocas só na loja.')
  end

  it 'does not read again what the audit rated as answered by the AI after the handoff' do
    read = handoff
    before = handoff
    { read => now - 2.hours, before => now - 2.days }.each do |item, at|
      create(:crm_ai_audit_review, account: account, subject: item.conversation, conversation: item.conversation, handled_by: 'ai',
                                   status: 'rated', updated_at: at)
    end
    allow(client).to receive(:chat).and_return(answer(nil))

    coach.perform

    expect(client).to have_received(:chat).once
    expect(Crm::Ai::Client).to have_received(:new).with(hash_including(conversation: before.conversation))
  end

  it 'reviews at most the one limit of conversations' do
    3.times { handoff }
    setting.update!(self_learning_daily_limit: 2)
    allow(client).to receive(:chat).and_return(answer(nil))

    coach.perform

    expect(client).to have_received(:chat).twice
  end

  it 'does nothing while self-learning is off or the CRM AI is blocked' do
    handoff
    allow(client).to receive(:chat)
    setting.update!(self_learning_enabled: false)
    expect(coach.perform).to eq(0)

    setting.update!(self_learning_enabled: true)
    allow(Crm::Ai::Client).to receive(:account_blocked_reason).and_return(:over_budget)
    expect(coach.perform).to eq(0)

    expect(client).not_to have_received(:chat)
  end

  it 'creates nothing when the instructions are not the problem' do
    handoff
    allow(client).to receive(:chat).and_return(answer(nil))

    expect(coach.perform).to eq(0)
    expect(CrmKnowledgeSuggestion.count).to eq(0)
  end

  it 'drops suggestions with personal data, about the customer, already in the instructions or not JSON' do
    handoffs = Array.new(5) { |index| handoff(at: now - 1.day + index.minutes) }
    handoffs[2].conversation.contact.update!(name: 'Mariana Souza')
    allow(client).to receive(:chat).and_return(
      answer(title: 'Contato', content: 'Mande os pedidos para trocas@loja.com.br.'),
      answer(title: 'Telefone', content: 'Passe o telefone (11) 98765-4321 para quem pedir troca.'),
      answer(title: 'Cliente', content: 'Com Mariana Souza, peça o pedido.'),
      answer(title: 'Cordialidade', content: 'Seja cordial.'),
      Crm::Ai::Result.success(content: 'Não sei.', usage: nil)
    )

    expect(coach.perform).to eq(0)
    expect(client).to have_received(:chat).exactly(5).times
    expect(CrmKnowledgeSuggestion.count).to eq(0)
  end

  it 'drops a suggestion that names a customer whose name starts or ends with an accent' do
    first = handoff(at: now - 2.days)
    second = handoff(at: now - 1.day)
    first.conversation.contact.update!(name: 'Ângela Romã')
    second.conversation.contact.update!(name: 'José')
    allow(client).to receive(:chat).and_return(
      answer(title: 'Cliente', content: 'Com ângela romã, confirme o endereço.'),
      answer(title: 'Cliente', content: 'Quando falar com José, peça o pedido.')
    )

    expect(coach.perform).to eq(0)
    expect(CrmKnowledgeSuggestion.count).to eq(0)
  end

  it 'only reads handoffs where the agent gave up, in the last days, with an agent still there' do
    handoff(reason: 'customer_asked')
    handoff(reason: 'manual')
    handoff(reason: 'ai_unavailable')
    handoff(at: now - 8.days)
    handoff(agent: nil)
    handoff(agent: create(:crm_ai_agent))
    limit = handoff(reason: 'reply_limit')
    allow(client).to receive(:chat).and_return(answer(rule))

    expect(coach.perform).to eq(1)
    expect(client).to have_received(:chat).once
    expect(client).to have_received(:chat).with(hash_including(prompt: include('reached its reply limit')))
    expect(CrmKnowledgeSuggestion.last.source_conversation).to eq(limit.conversation)
  end

  it 'gives at most one instruction suggestion per conversation and skips analyzed handoffs' do
    done = handoff
    create(:crm_knowledge_suggestion, :instruction, account: account, crm_ai_agent: ai_agent, source_conversation: done.conversation)
    create(:crm_ai_handoff, account: account, conversation: done.conversation, crm_ai_agent: ai_agent, created_at: now - 1.hour)
    analyzed = handoff
    create(:crm_ai_usage, account: account, feature: 'instruction_coach', source_type: 'CrmAiHandoff', source_id: analyzed.id)
    allow(client).to receive(:chat)

    expect(coach.perform).to eq(0)
    expect(client).not_to have_received(:chat)
  end

  it 'still reads a conversation that gave a knowledge suggestion' do
    item = handoff
    create(:crm_knowledge_suggestion, account: account, source_conversation: item.conversation)
    allow(client).to receive(:chat).and_return(answer(rule))

    expect(coach.perform).to eq(1)
  end

  it 'reads at most a few conversations per run, oldest first' do
    oldest = handoff(at: now - 6.days)
    6.times { |index| handoff(at: now - 2.days + index.minutes) }
    allow(client).to receive(:chat).and_return(answer(nil))

    coach.perform

    expect(client).to have_received(:chat).exactly(described_class::MAX_PER_RUN).times
    expect(Crm::Ai::Client).to have_received(:new).with(hash_including(source: oldest))
  end

  it 'stops at the first call the provider refuses' do
    2.times { |index| handoff(at: now - 1.day + index.minutes) }
    allow(client).to receive(:chat) do
      CrmAiProviderKey.find_by(account: account).refused!('unauthorized')
      Crm::Ai::Result.failure('unauthorized', usage: nil, refused: true)
    end

    run = CrmAiBackgroundRun.new(account: account, kind: 'instruction_coach', started_at: now)

    expect(coach.perform(run: run)).to eq(0)
    expect(client).to have_received(:chat).once
    expect(run).to have_attributes(items_processed: 0, skip_reason: nil, stopped_code: 'unauthorized')
  end

  it 'counts apart the conversations the AI did not answer' do
    3.times { |index| handoff(at: now - 1.day + index.minutes) }
    allow(client).to receive(:chat).and_return(answer(nil), Crm::Ai::Result.failure('timeout', usage: nil), answer(nil))
    run = CrmAiBackgroundRun.new(account: account, kind: 'instruction_coach', started_at: now)

    coach.perform(run: run)

    expect(run).to have_attributes(items_processed: 2, skip_reason: nil, details: { 'failed' => 1 })
  end

  it 'stops when a call is blocked' do
    2.times { |index| handoff(at: now - 1.day + index.minutes) }
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.blocked(:over_budget, usage: nil))

    expect(coach.perform).to eq(0)
    expect(client).to have_received(:chat).once
  end

  it 'reads with the main AI also what an agent without a key could not solve' do
    without_key = create(:crm_ai_agent, account: account, provider: 'gemini', model: 'gemini-3.5-flash-lite')
    item = handoff(agent: without_key)
    allow(client).to receive(:chat).and_return(answer(rule))

    expect(coach.perform).to eq(1)
    expect(CrmKnowledgeSuggestion.last).to have_attributes(source_conversation: item.conversation, crm_ai_agent: without_key)
  end

  it 'skips agents without room for more instructions and fits the text in the room left' do
    ai_agent.update!(instructions: 'x' * (CrmAiAgent::MAX_INSTRUCTIONS - 50))
    handoff
    allow(client).to receive(:chat)
    expect(coach.perform).to eq(0)
    expect(client).not_to have_received(:chat)

    ai_agent.update!(instructions: 'x' * (CrmAiAgent::MAX_INSTRUCTIONS - 202))
    allow(client).to receive(:chat).and_return(answer(title: 'Regra', content: 'y' * 500))
    expect(coach.perform).to eq(1)
    suggestion = CrmKnowledgeSuggestion.last
    expect(suggestion.content.length).to eq(200)
    suggestion.approve!(user: create(:user, account: account, role: :administrator))
    expect(ai_agent.reload.instructions.length).to eq(CrmAiAgent::MAX_INSTRUCTIONS)
  end
end
