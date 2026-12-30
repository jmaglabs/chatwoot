require 'rails_helper'

RSpec.describe Crm::Ai::ReplySuggestion do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:human) { create(:user, account: account, role: :agent) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:client) { instance_double(Crm::Ai::Client) }

  before do
    allow(Crm::Ai::Client).to receive(:new).and_return(client)
  end

  def add_message(text, type: :incoming, private: false)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: type,
                     private: private, content: text, sender: type == :incoming ? conversation.contact : human)
  end

  def suggest
    described_class.new(conversation: conversation, user: human).perform
  end

  it 'drafts a reply without creating any message' do
    add_message('Olá, vocês entregam em Campinas?')
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: "  Entregamos sim.\n", usage: nil))

    result = nil
    expect { result = suggest }.not_to change(Message, :count)

    expect(result).to be_ok
    expect(result.content).to eq('Entregamos sim.')
    expect(Crm::Ai::Client).to have_received(:new).with(account: account, feature: 'reply_suggestion', source: human,
                                                        conversation: conversation)
  end

  it 'sends the public history, never private notes' do
    add_message('Olá, vocês entregam em Campinas?')
    add_message('Nota interna: cliente VIP', type: :outgoing, private: true)
    add_message('Olá! Vou verificar.', type: :outgoing)
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: 'ok', usage: nil))

    suggest

    expect(client).to have_received(:chat) do |args|
      expect(args[:prompt]).to include("Customer: Olá, vocês entregam em Campinas?\nAgent: Olá! Vou verificar.")
      expect(args[:prompt]).not_to include('Nota interna')
      expect(args[:system]).to include('draft reply', 'Never invent')
      expect(args[:max_tokens]).to eq(described_class::MAX_TOKENS)
    end
  end

  it 'uses the instructions of the CRM AI agent of the inbox and only what that agent may read' do
    item = create(:crm_knowledge_item, account: account, title: 'Frete', content: 'Frete grátis acima de R$ 200.')
    create(:crm_knowledge_item, account: account, title: 'Interno', content: 'Comissão de 5%.')
    agent = create(:crm_ai_agent, account: account, instructions: 'Trate por você.', knowledge_scope: 'selected', knowledge_item_ids: [item.id])
    agent.crm_ai_agent_inboxes.create!(inbox: inbox)
    add_message('Quanto é o frete?')
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: 'Frete grátis acima de R$ 200.', usage: nil))

    suggest

    expect(client).to have_received(:chat) do |args|
      expect(args[:system]).to include('Trate por você.', 'Frete grátis')
      expect(args[:system]).not_to include('Comissão')
    end
  end

  it 'adds the account knowledge base and the notes about the contact' do
    create(:crm_knowledge_item, account: account, title: 'Entregas', content: 'Entregamos em Campinas em 2 dias.')
    create(:crm_knowledge_item, account: account, title: 'Antigo', content: 'Texto desativado.', active: false)
    create(:crm_contact_memory, account: account, contact: conversation.contact, content: 'Prefere contato pela manhã.')
    other = create(:account)
    create(:crm_knowledge_item, account: other, title: 'Outra conta', content: 'Não pode aparecer.')
    add_message('Vocês entregam em Campinas?')
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: 'Entregamos sim.', usage: nil))

    suggest

    expect(client).to have_received(:chat) do |args|
      expect(args[:system]).to include('## Company knowledge base', 'Entregamos em Campinas em 2 dias.')
      expect(args[:system]).to include('## What the company knows about this customer', 'Prefere contato pela manhã.')
      expect(args[:system]).not_to include('Texto desativado.')
      expect(args[:system]).not_to include('Não pode aparecer.')
    end
  end

  it 'reads the other conversations of the contact only when the person may open them', :aggregate_failures do
    contact = create(:contact, account: account)
    chats = %w[Vendas Suporte].map do |name|
      inbox = create(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false).inbox
      create(:conversation, account: account, inbox: inbox, contact: contact).tap do |chat|
        create(:message, account: account, inbox: inbox, conversation: chat, content: "Falo com #{name}")
      end
    end
    member = create(:user, account: account, role: :agent)
    create(:inbox_member, inbox: chats.first.inbox, user: member)
    prompts = []
    allow(client).to receive(:chat) do |args|
      prompts << args[:system]
      Crm::Ai::Result.success(content: 'Oi', usage: nil)
    end

    [member, create(:user, account: account, role: :administrator)].each do |user|
      described_class.new(conversation: chats.first, user: user).perform
    end

    expect(prompts.first).not_to include('Falo com Suporte')
    expect(prompts.last).to include('## Other conversations of this same customer', 'Falo com Suporte')
  end

  it 'matches the knowledge base to the last customer messages' do
    stub_const('Crm::Ai::Context::KNOWLEDGE_CHARS', 60)
    create(:crm_knowledge_item, account: account, title: 'Entregas', content: 'Entregamos em Campinas em 2 dias.')
    create(:crm_knowledge_item, account: account, title: 'Pagamento', content: 'Aceitamos boleto e cartão de crédito.')
    add_message('Aceitam boleto?')
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: 'Sim.', usage: nil))

    suggest

    expect(client).to have_received(:chat) do |args|
      expect(args[:system]).to include('Aceitamos boleto')
      expect(args[:system]).not_to include('Entregamos em Campinas')
    end
  end

  it 'keeps only the last messages, each truncated' do
    stub_const("#{described_class}::HISTORY_LIMIT", 2)
    add_message('primeira')
    add_message('segunda')
    add_message('x' * 3_000)
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: 'ok', usage: nil))

    suggest

    expect(client).to have_received(:chat) do |args|
      expect(args[:prompt]).not_to include('primeira')
      expect(args[:prompt]).to include('segunda')
      expect(args[:prompt]).not_to include('x' * 2_001)
    end
  end

  it 'does not call the AI for a conversation without public messages' do
    add_message('só nota', type: :outgoing, private: true)
    allow(client).to receive(:chat)

    result = suggest

    expect(result.error_code).to eq('empty_conversation')
    expect(client).not_to have_received(:chat)
  end

  it 'returns blocked and failed calls as they are' do
    add_message('Oi')
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.blocked(:provider_missing, usage: nil))
    expect(suggest.blocked_reason).to eq(:provider_missing)

    allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('timeout', usage: nil))
    expect(suggest.error_code).to eq('timeout')

    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: '  ', usage: nil))
    expect(suggest.error_code).to eq('empty_reply')
  end
end
