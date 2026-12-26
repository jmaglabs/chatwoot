require 'rails_helper'

# Message#mark_pending_conversation_as_open_for_human_response: what a person of the
# team sends opens a pending conversation; what the AI or a bot sends does not.
RSpec.describe Conversations::OpenOnHumanReply do
  let(:account) { create(:account) }
  let(:channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end
  let(:inbox) { channel.inbox }
  let(:ana) { create(:user, account: account, role: :agent, name: '[TESTE] Ana') }
  let!(:ai) { create(:crm_ai_agent, account: account).tap { |item| item.crm_ai_agent_inboxes.create!(inbox: inbox) } }
  let(:conversation) do
    create(:conversation, account: account, inbox: inbox, contact: create(:contact, account: account), status: :pending)
  end

  def send_message(sender: ana, **attrs)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, sender: sender,
                     content: '[TESTE] Oi', **attrs)
  end

  before do
    create(:inbox_member, inbox: inbox, user: ana)
    # The customer wrote: the WhatsApp window is open for location and contact cards.
    create(:message, account: account, inbox: inbox, conversation: conversation, sender: conversation.contact,
                     message_type: :incoming, content: '[TESTE] Olá')
  end

  it 'opens a pending conversation a person answers, which stays with that person in the Atendimento' do
    send_message

    expect(conversation.reload).to have_attributes(status: 'open', assignee: nil)
    expect(CrmAiHandoff.find_by!(conversation: conversation)).to have_attributes(status: 'acknowledged', acknowledged_by: ana)
  end

  it 'opens it for an attachment and for a template' do
    message = build(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, sender: ana,
                              content: nil)
    message.attachments.new(account_id: account.id, file_type: :image, file: fixture_file_upload(Rails.root.join('spec/assets/avatar.png'),
                                                                                                 'image/png'))
    message.save!
    expect(conversation.reload).to have_attributes(status: 'open', assignee: nil)

    conversation.update!(status: :pending)
    send_message(additional_attributes: { template_params: { name: 'boas_vindas', language: 'pt_BR' } })
    expect(conversation.reload).to have_attributes(status: 'open', assignee: nil)
  end

  it 'opens it when a person sends a location' do
    SharedAttachments::LocationService.new(conversation: conversation, user: ana,
                                           params: { latitude: -23.5505, longitude: -46.6333, name: '[TESTE] Loja' }).perform

    expect(conversation.reload).to have_attributes(status: 'open', assignee: nil)
  end

  it 'opens it when a person sends a contact' do
    card = create(:contact, account: account, name: '[TESTE] Maria', phone_number: '+5511988887777')

    SharedAttachments::ContactsService.new(conversation: conversation, user: ana, params: { contact_ids: [card.id] }).perform

    expect(conversation.reload).to have_attributes(status: 'open', assignee: nil)
  end

  it 'opens it when a person runs a macro that sends a message' do
    # With "Só o atribuído responde" on, the macro skips the message of who does not have the conversation.
    account.update!(reply_only_assignee: false)
    macro = create(:macro, account: account, actions: [{ 'action_name' => 'send_message', 'action_params' => ['[TESTE] Pronto'] }])

    Macros::ExecutionService.new(macro, conversation, ana).perform

    expect(conversation.reload).to have_attributes(status: 'open', assignee: nil)
  end

  it 'keeps the person who already had it' do
    bia = create(:user, account: account, role: :agent, name: '[TESTE] Bia')
    create(:inbox_member, inbox: inbox, user: bia)
    conversation.update!(assignee: bia)

    send_message

    expect(conversation.reload).to have_attributes(status: 'open', assignee: bia)
  end

  it 'does not let the automatic assignment give it to someone else' do
    inbox.update!(enable_auto_assignment: true)
    expect(AutoAssignment::AgentAssignmentService).not_to receive(:new)

    send_message

    expect(conversation.reload).to have_attributes(status: 'open', assignee: nil)
  end

  it 'opens it for a reply sent from the native app of the channel' do
    send_message(sender: nil, content_attributes: { external_echo: true })

    expect(conversation.reload.status).to eq('open')
  end

  it 'keeps it pending for what the AI, an automation or a private note sends' do
    send_message(sender: ai.agent_bot)
    send_message(content_attributes: { automation_rule_id: 1 })
    send_message(private: true)

    expect(conversation.reload).to have_attributes(status: 'pending', assignee: nil)
  end

  it 'keeps it pending for a macro that waits for silence while the AI is in charge' do
    run = MacroRun.start(macro: create(:macro, account: account), conversation: conversation, user: ana)

    send_message(content_attributes: { macro_run_id: run.id })

    expect(conversation.reload).to have_attributes(status: 'pending', assignee: nil)
  end

  it 'does not count a reaction' do
    create(:message_reaction, message: conversation.messages.incoming.first, side: :business)

    expect(conversation.reload.status).to eq('pending')
  end

  it 'leaves open and resolved conversations as they are' do
    conversation.update!(status: :resolved)

    send_message

    expect(conversation.reload.status).to eq('resolved')
  end
end
