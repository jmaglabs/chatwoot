require 'rails_helper'

RSpec.describe 'MCP server tools', type: :request do
  let(:account) { create(:account) }
  let(:bot) { create(:agent_bot, account: account, outgoing_url: nil, name: 'Claude') }
  let(:inbox) { create(:inbox, account: account) }
  let(:other_inbox) { create(:inbox, account: account) }
  let(:contact) { create(:contact, account: account, name: 'Ana') }
  let!(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact, status: :pending) }
  let!(:hidden_conversation) { create(:conversation, account: account, inbox: other_inbox, status: :pending) }

  before { create(:agent_bot_inbox, agent_bot: bot, inbox: inbox) }

  def call_tool(name, arguments = {})
    post '/mcp', params: { jsonrpc: '2.0', id: 1, method: 'tools/call', params: { name: name, arguments: arguments } }.to_json,
                 headers: { 'Authorization' => "Bearer #{bot.access_token.token}", 'Content-Type' => 'application/json' }
    response.parsed_body['result']
  end

  def data(result)
    expect(result['isError']).to be(false)
    result['structuredContent']
  end

  it 'only sees the inboxes and conversations the bot is connected to' do
    create(:agent_bot_inbox, agent_bot: bot, inbox: create(:inbox, account: account), status: :inactive)

    expect(data(call_tool('list_inboxes'))['inboxes'].pluck('id')).to eq([inbox.id])
    expect(data(call_tool('list_conversations'))['conversations'].pluck('conversation_id')).to eq([conversation.display_id])

    result = call_tool('get_conversation', conversation_id: hidden_conversation.display_id)
    expect(result['isError']).to be(true)
    expect(call_tool('list_conversations', inbox_id: other_inbox.id)['isError']).to be(true)
  end

  it 'reads the messages of a conversation, oldest first, with paging' do
    first = create(:message, conversation: conversation, account: account, inbox: inbox, content: 'Oi', message_type: :incoming)
    create(:message, conversation: conversation, account: account, inbox: inbox, content: 'Preciso de ajuda', message_type: :incoming)

    payload = data(call_tool('get_conversation', conversation_id: conversation.display_id, limit: 1))
    expect(payload['messages'].pluck('content')).to eq(['Preciso de ajuda'])
    expect(payload['has_older']).to be(true)
    expect(payload.dig('conversation', 'contact', 'name')).to eq('Ana')

    older = data(call_tool('get_conversation', conversation_id: conversation.display_id, before_message_id: first.id + 1))
    expect(older['messages'].pluck('id')).to eq([first.id])
  end

  context 'when the account keeps private notes away from bots' do
    before do
      create(:message, conversation: conversation, account: account, inbox: inbox, content: 'Oi', message_type: :incoming)
      create(:message, conversation: conversation, account: account, inbox: inbox, content: 'Nota interna',
                       message_type: :outgoing, private: true)
      create(:message, conversation: conversation, account: account, inbox: inbox, content: 'Olá', message_type: :outgoing)
    end

    it 'shows private notes by default' do
      payload = data(call_tool('get_conversation', conversation_id: conversation.display_id))
      expect(payload['messages'].pluck('content')).to include('Nota interna')
    end

    it 'leaves private notes out of the messages and the paging' do
      account.update!(bots_read_private_notes: false)

      public_ids = conversation.messages.where(private: false).order(:id).pluck(:id)

      payload = data(call_tool('get_conversation', conversation_id: conversation.display_id))
      expect(payload['messages'].pluck('id')).to eq(public_ids)
      expect(payload['messages'].pluck('content')).not_to include('Nota interna')
      expect(payload['has_older']).to be(false)

      # Paging only walks public messages: the oldest one has nothing older.
      oldest = data(call_tool('get_conversation', conversation_id: conversation.display_id, limit: 1,
                                                  before_message_id: public_ids.second))
      expect(oldest['messages'].pluck('id')).to eq([public_ids.first])
      expect(oldest['has_older']).to be(false)
    end
  end

  it 'replies as the bot only while the conversation is pending, and writes private notes anytime' do
    result = data(call_tool('send_message', conversation_id: conversation.display_id, content: 'Olá! Como posso ajudar?'))
    message = Message.find(result['message_id'])
    expect(message).to have_attributes(sender: bot, message_type: 'outgoing', private: false)

    conversation.update!(status: :open)
    blocked = call_tool('send_message', conversation_id: conversation.display_id, content: 'Mais uma')
    expect(blocked['isError']).to be(true)
    expect(conversation.messages.where(content: 'Mais uma')).to be_empty

    note = data(call_tool('add_private_note', conversation_id: conversation.display_id, content: 'Cliente quer boleto'))
    expect(Message.find(note['message_id'])).to have_attributes(private: true, sender: bot)
  end

  it 'adds existing labels, removes labels and refuses unknown ones' do
    create(:label, account: account, title: 'vip')
    conversation.update_labels(%w[old])

    expect(data(call_tool('update_labels', conversation_id: conversation.display_id, add: ['VIP'], remove: ['old']))['labels']).to eq(['vip'])
    expect(call_tool('update_labels', conversation_id: conversation.display_id, add: ['nope'])['isError']).to be(true)
  end

  it 'refuses a label that is only for contacts' do
    create(:label, account: account, title: 'cliente_antigo', applies_to: :contact)
    create(:label, account: account, title: 'suporte', applies_to: :conversation)

    expect(call_tool('update_labels', conversation_id: conversation.display_id, add: ['cliente_antigo'])['isError']).to be(true)
    expect(data(call_tool('update_labels', conversation_id: conversation.display_id, add: ['suporte']))['labels']).to eq(['suporte'])
  end

  it 'hands the conversation to a team and an inbox agent with a private note' do
    team = create(:team, account: account)
    agent = create(:user, account: account)
    create(:inbox_member, inbox: inbox, user: agent)
    outsider = create(:user, account: account)

    targets = data(call_tool('list_handoff_targets', inbox_id: inbox.id))
    expect(targets['agents'].pluck('id')).to include(agent.id)

    refused = call_tool('handoff_to_human', conversation_id: conversation.display_id, assignee_id: outsider.id)
    expect(refused['isError']).to be(true)
    expect(conversation.reload).to be_pending

    data(call_tool('handoff_to_human', conversation_id: conversation.display_id, team_id: team.id, assignee_id: agent.id,
                                       note: 'Cliente pediu o financeiro'))
    expect(conversation.reload).to have_attributes(status: 'open', team_id: team.id, assignee_id: agent.id)
    expect(conversation.messages.where(private: true, content: 'Cliente pediu o financeiro')).to exist
  end

  it 'does not reassign a conversation that is already with a human' do
    team = create(:team, account: account)
    conversation.update!(status: :open)

    refused = call_tool('handoff_to_human', conversation_id: conversation.display_id, team_id: team.id, note: 'Outra nota')
    expect(refused['isError']).to be(true)
    expect(conversation.reload).to have_attributes(status: 'open', team_id: nil)
    expect(conversation.messages.where(content: 'Outra nota')).not_to exist
  end

  it 'reads and updates contacts of its conversations only' do
    payload = data(call_tool('update_contact', contact_id: contact.id, name: 'Ana Souza', custom_attributes: { plano: 'pro' }))
    expect(payload['contact']).to include('name' => 'Ana Souza', 'custom_attributes' => { 'plano' => 'pro' })
    expect(data(call_tool('get_contact', contact_id: contact.id)).dig('contact', 'name')).to eq('Ana Souza')

    expect(call_tool('get_contact', contact_id: hidden_conversation.contact_id)['isError']).to be(true)
    expect(call_tool('update_contact', contact_id: contact.id, email: 'invalido')['isError']).to be(true)
  end

  it 'writes each call to the audit log without the message content' do
    call_tool('send_message', conversation_id: conversation.display_id, content: 'Segredo do cliente')
    call_tool('get_conversation', conversation_id: hidden_conversation.display_id)

    audits = Audited::Audit.where(auditable: bot, action: 'mcp_call').order(:id)
    expect(audits.map(&:audited_changes)).to eq([
                                                  { 'bot_name' => 'Claude', 'tool' => 'send_message', 'ok' => true,
                                                    'conversation_id' => conversation.display_id },
                                                  { 'bot_name' => 'Claude', 'tool' => 'get_conversation', 'ok' => false }
                                                ])
    expect(audits.first).to have_attributes(associated_type: 'Account', associated_id: account.id)
    expect(audits.to_json).not_to include('Segredo')
  end
end
