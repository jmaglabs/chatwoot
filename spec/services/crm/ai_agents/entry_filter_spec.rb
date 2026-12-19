require 'rails_helper'

RSpec.describe Crm::AiAgents::EntryFilter do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:agent) { create(:crm_ai_agent, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:funnel) { create(:crm_funnel, account: account) }

  before { agent.crm_ai_agent_inboxes.create!(inbox: inbox) }

  def says(text)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                     sender: conversation.contact, content: text)
  end

  def pass?(filters, message = conversation.messages.incoming.last)
    agent.update!(filters: filters)
    described_class.new(agent, conversation, message).pass?
  end

  it 'lets everything in without filters' do
    expect(pass?({}, says('Oi'))).to be(true)
  end

  it 'matches the keywords without case nor accents, in the recent burst' do
    says('Bom dia')
    message = says('Quero saber da PROMOÇÃO')

    expect(pass?({ 'keywords' => ['promocao'] }, message)).to be(true)
    expect(pass?({ 'keywords' => ['boleto'] }, message)).to be(false)
  end

  it 'never reads a message that came after the one being answered' do
    message = says('Oi')
    says('promoção')

    expect(pass?({ 'keywords' => ['promoção'] }, message)).to be(false)
  end

  it 'uses the labels of the conversation and of the contact, and an exclusion wins' do
    create(:label, account: account, title: 'vip')
    create(:label, account: account, title: 'bloqueado')
    message = says('Oi')
    conversation.contact.update!(label_list: ['vip'])

    expect(pass?({ 'include_labels' => ['VIP'] }, message)).to be(true)
    conversation.update!(label_list: ['bloqueado'])
    expect(pass?({ 'include_labels' => ['vip'], 'exclude_labels' => ['bloqueado'] }, message)).to be(false)
  end

  it 'uses open cards and never leaves out a contact without one' do
    message = says('Oi')

    expect(pass?({ 'exclude_funnel_ids' => [funnel.id] }, message)).to be(true)
    expect(pass?({ 'include_funnel_ids' => [funnel.id] }, message)).to be(false)
    create(:crm_task, funnel: funnel, contact: conversation.contact)
    expect(pass?({ 'include_funnel_ids' => [funnel.id] }, message)).to be(true)
    expect(pass?({ 'exclude_funnel_ids' => [funnel.id] }, message)).to be(false)
  end

  it 'only filters the entry: once the AI answered it goes on' do
    first = says('Oi')
    Crm::AiAgents.send_to_customer(agent: agent, conversation: conversation, content: 'Olá', source_message_id: first.id)

    expect(pass?({ 'keywords' => ['boleto'] }, says('Tudo bem?'))).to be(true)
  end

  it 'does not filter a conversation passed by another agent or in an inbox with a router' do
    message = says('Oi')
    CrmAiConversationAgent.assign!(conversation, agent, from: nil, on_purpose: true)

    expect(pass?({ 'keywords' => ['boleto'] }, message)).to be(true)
  end

  it 'keeps only the lists with something, without repeats' do
    expect(described_class.normalize({ 'keywords' => [' Promoção ', 'promocao', ''], 'include_labels' => [],
                                       'include_funnel_ids' => %w[3 x] }))
      .to eq('keywords' => ['promocao'], 'include_funnel_ids' => [3])
  end
end
