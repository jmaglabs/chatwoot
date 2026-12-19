require 'rails_helper'

RSpec.describe Crm::Chatbots::Triggers do
  let(:conversation) { create(:conversation) }
  let(:inbox) { conversation.inbox }

  def chatbot(*triggers, **attrs)
    flow = { 'triggers' => triggers.map(&:stringify_keys), 'start' => 'b1', 'blocks' => [{ 'id' => 'b1', 'type' => 'end' }] }
    create(:crm_chatbot, account: conversation.account, inbox: inbox, flow: flow, **attrs)
  end

  def keyword(*words, match: 'contains')
    { type: 'keyword', match: match, keywords: words }
  end

  def found(*texts)
    described_class.new(conversation, texts).chatbot
  end

  it 'prefers a keyword, then the first contact, then any message' do
    any = chatbot({ type: 'any_message' })
    first = chatbot({ type: 'first_contact' })
    price = chatbot(keyword('preço'))

    expect(found('Qual o PRECO?')).to eq(price)
    expect(found('oi')).to eq(first)

    create(:message, conversation: conversation, account: conversation.account, inbox: inbox, message_type: :outgoing)
    expect(found('oi')).to eq(any)
  end

  it 'chooses the longest keyword and, on a tie, the oldest chatbot' do
    short = chatbot(keyword('boleto'))
    long = chatbot(keyword('segunda via do boleto'))
    chatbot(keyword('boleto'))

    expect(found('quero a segunda via do boleto')).to eq(long)
    expect(found('boleto')).to eq(short)
    expect(found('boletos')).to be_nil
  end

  it 'compares the whole message or its start' do
    exact = chatbot(keyword('menu', match: 'exact'))
    start = chatbot(keyword('quero', match: 'starts_with'))

    expect(found('Menu!')).to eq(exact)
    expect(found('menu do dia')).to be_nil
    expect(found('Quero comprar')).to eq(start)
    expect(found('eu quero')).to be_nil
  end

  it 'only sees live chatbots of the inbox' do
    chatbot(keyword('oi'), enabled: false)
    create(:crm_chatbot, account: conversation.account, inbox: inbox)
    other = create(:inbox, account: conversation.account)
    create(:crm_chatbot, account: conversation.account, inbox: other, flow: { 'triggers' => [{ 'type' => 'any_message' }], 'blocks' => [] })

    expect(found('oi')).to be_nil
  end

  it 'knows a customer who wrote before in another conversation' do
    chatbot({ type: 'first_contact' })
    old = create(:conversation, account: conversation.account, inbox: inbox, contact: conversation.contact)
    expect(found('oi')).to be_present

    create(:message, conversation: old, account: old.account, inbox: inbox, message_type: :incoming)
    expect(found('oi')).to be_nil
  end
end
