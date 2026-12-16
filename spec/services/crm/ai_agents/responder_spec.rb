require 'rails_helper'

RSpec.describe Crm::AiAgents::Responder do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:human) { create(:user, account: account, role: :agent) }
  let(:team) { create(:team, account: account) }
  let!(:agent) do
    create(:crm_ai_agent, :enabled, account: account, name: 'Luna', max_replies_per_conversation: 3).tap do |item|
      item.crm_ai_agent_inboxes.create!(inbox: inbox)
    end
  end
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:bot) { agent.agent_bot }

  before do
    create(:inbox_member, inbox: inbox, user: human)
    allow(Crm::Ai::Client).to receive(:new).and_return(client)
  end

  def customer_says(text)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                     sender: conversation.contact, content: text)
  end

  def success(content, tool_calls: [])
    Crm::Ai::Result.success(content: content, tool_calls: tool_calls, usage: nil)
  end

  def bot_replies
    conversation.messages.outgoing.where(private: false, sender: bot)
  end

  it 'answers the last customer message once, as the agent bot, with history and knowledge' do
    customer_says('Olá')
    message = customer_says('Que horas vocês abrem?')
    allow(client).to receive(:chat).and_return(success('Abrimos às 9h.'))

    described_class.new(message).perform
    described_class.new(message).perform

    expect(bot_replies.pluck(:content, :source_id)).to eq([['Abrimos às 9h.', "crm-ai-agent-message-#{message.id}"]])
    expect(client).to have_received(:chat).once.with(
      hash_including(messages: [{ role: 'user', content: 'Olá' }, { role: 'user', content: 'Que horas vocês abrem?' }],
                     system: a_string_including('Seja cordial.', 'Abrimos das 9h às 18h.'),
                     tools: [Crm::AiAgents::HandoffTool])
    )
    expect(Crm::Ai::Client).to have_received(:new).with(account: account, feature: 'agent', source: agent, conversation: conversation)
    expect(conversation.reload).to be_pending
    expect(conversation.messages.where(sender: bot).last.send(:human_response?)).to be(false)
  end

  it 'only answers the newest customer message (debounce)' do
    first = customer_says('Oi')
    customer_says('Tudo bem?')
    allow(client).to receive(:chat)

    described_class.new(first).perform

    expect(client).not_to have_received(:chat)
  end

  it 'stays quiet when a human is assigned, the agent is off or the inbox has no agent' do
    message = customer_says('Oi')
    allow(client).to receive(:chat)

    conversation.update!(assignee: human)
    described_class.new(message).perform
    conversation.update!(assignee: nil)
    agent.update!(enabled: false)
    described_class.new(message).perform

    expect(client).not_to have_received(:chat)
  end

  it 'hands off through the tool: team, agent, open status, note, customer message and AI paused' do
    create(:team_member, team: team, user: human)
    agent.update!(handoff_team_id: team.id, handoff_assignee_id: human.id, handoff_message: 'Vou chamar uma pessoa.')
    message = customer_says('Quero falar com um humano')
    call = { id: 'c1', name: 'handoff', arguments: { 'reason' => 'customer_asked', 'summary' => 'Cliente quer atendente' } }
    allow(client).to receive(:chat).and_return(success('Transferindo.', tool_calls: [call]))

    described_class.new(message).perform

    handoff = CrmAiHandoff.find_by!(conversation: conversation)
    expect(handoff).to have_attributes(reason: 'customer_asked', status: 'open', summary: 'Cliente quer atendente', crm_ai_agent: agent)
    expect(conversation.reload).to have_attributes(status: 'open', team_id: team.id, assignee_id: human.id)
    expect(bot_replies.pluck(:content)).to eq(['Vou chamar uma pessoa.'])
    note = conversation.messages.where(private: true, sender: bot).last
    expect(note.content).to include('Luna', 'Cliente quer atendente')

    described_class.new(customer_says('Alô?')).perform
    expect(client).to have_received(:chat).once
  end

  it 'records one ai_unavailable handoff and says nothing to the customer when the AI is blocked' do
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.blocked(:no_budget, usage: nil))

    described_class.new(customer_says('Oi')).perform
    described_class.new(customer_says('Oi de novo')).perform

    expect(CrmAiHandoff.where(conversation: conversation).pluck(:reason, :summary)).to eq([%w[ai_unavailable no_budget]])
    expect(bot_replies).to be_empty
    expect(client).to have_received(:chat).once
  end

  it 'treats provider errors and empty replies as unavailable' do
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('timeout', usage: nil))
    described_class.new(customer_says('Oi')).perform
    expect(CrmAiHandoff.last).to have_attributes(reason: 'ai_unavailable', summary: 'timeout')

    CrmAiHandoff.last.release!
    allow(client).to receive(:chat).and_return(success(' '))
    described_class.new(customer_says('Oi?')).perform
    expect(CrmAiHandoff.where(reason: 'ai_unavailable').count).to eq(2)
    expect(bot_replies).to be_empty
  end

  it 'hands off without calling the AI when the reply limit is reached' do
    allow(client).to receive(:chat).and_return(success('Ok.'))
    3.times { |index| described_class.new(customer_says("Pergunta #{index}")).perform }
    expect(bot_replies.count).to eq(3)

    described_class.new(customer_says('Mais uma')).perform

    expect(client).to have_received(:chat).exactly(3).times
    expect(CrmAiHandoff.last).to have_attributes(reason: 'reply_limit', status: 'open')
  end

  it 'counts the limit again after the conversation is given back to the AI' do
    allow(client).to receive(:chat).and_return(success('Ok.'))
    3.times { |index| described_class.new(customer_says("Pergunta #{index}")).perform }
    described_class.new(customer_says('Mais uma')).perform
    travel 1.second
    CrmAiHandoff.last.release!
    travel 1.second

    described_class.new(customer_says('Voltei')).perform

    expect(bot_replies.count).to eq(4)
  end
end
