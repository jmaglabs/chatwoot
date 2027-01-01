require 'rails_helper'

# What an AI writes to a customer goes as written. Variables ({{...}}) are filled only in what people configure.
RSpec.describe 'AI text sent to customers' do # rubocop:disable RSpec/DescribeClass
  include ActiveJob::TestHelper

  let(:account) { create(:account, name: 'Clínica Teste') }
  let(:inbox) { create(:inbox, account: account) }
  let(:contact) { create(:contact, account: account, name: 'Bia Souza') }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact, assignee: nil) }
  let(:person) { create(:user, account: account, role: :agent, name: 'Ana') }
  let(:agent) do
    create(:crm_ai_agent, account: account, name: 'Luna', handoff_message: 'Vou chamar uma pessoa, {{contact.first_name}}.').tap do |item|
      item.crm_ai_agent_inboxes.create!(inbox: inbox)
    end
  end
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:ai_text) { 'Use {{account.name}} no campo.' }

  before do
    agent
    create(:inbox_member, inbox: inbox, user: person)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, sender: contact,
                     content: 'Preciso de ajuda')
    clear_enqueued_jobs
    allow(Crm::Ai::Client).to receive(:new).and_return(client)
  end

  def ai_says(content, tool_calls: [])
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: content, tool_calls: tool_calls, usage: nil))
  end

  def sent_to_customer
    3.times { perform_enqueued_jobs(only: [Crm::SupportCases::ReplyJob, Crm::OutboundDeliveryJob]) }
    conversation.messages.outgoing.where(private: false).order(:id).pluck(:content)
  end

  def guided_reply
    note = Crm::AiAgents::Guidance.new(conversation: conversation, user: person, text: 'Oriente o cliente').perform(answer: false).note
    Crm::AiAgents::GuidedReply.new(note).perform
  end

  describe 'the answer of the agent' do
    it 'goes as the AI wrote it' do
      ai_says(ai_text)
      guided_reply

      expect(sent_to_customer).to eq([ai_text])
    end

    it 'keeps an image as a link' do
      ai_says('Veja: ![foto](https://example.com/a.png)')
      guided_reply

      expect(sent_to_customer).to eq(['Veja: [foto](https://example.com/a.png)'])
    end

    it 'goes as written also when it announces a person' do
      ai_says('Vou conectar você com um atendente sobre {{account.name}}.')
      guided_reply

      expect(sent_to_customer).to eq(['Vou conectar você com um atendente sobre {{account.name}}.'])
    end

    it 'still fills the variables of the message configured for the handoff' do
      ai_says('', tool_calls: [{ name: 'handoff', arguments: { 'reason' => 'customer_asked' } }])
      guided_reply

      expect(sent_to_customer).to eq(['Vou chamar uma pessoa, Bia.'])
    end
  end

  describe 'the answer of a case' do
    let(:support_case) { SupportCase.create!(conversation: conversation, title: 'Nota', details: 'Pediu a segunda via') }

    def team_answers(outcome)
      Crm::SupportCases::Reply.new(support_case: support_case, user: person, outcome: outcome, content: 'Feito.').perform
    end

    it 'goes as the AI wrote it' do
      ai_says(ai_text)
      team_answers('done')

      expect(sent_to_customer).to eq([ai_text])
    end

    it 'still fills the variables of the message that announces a person' do
      team_answers('escalate')

      expect(sent_to_customer).to eq(['Vou chamar uma pessoa, Bia.'])
    end
  end

  describe 'what a bot writes through the builder' do
    let(:bot) { create(:agent_bot, account: account) }

    def post_message(sender, params)
      Messages::MessageBuilder.new(sender, conversation, ActionController::Parameters.new(params)).perform
    end

    it 'goes as written through the API, while a person still fills variables' do
      expect(post_message(bot, { content: ai_text }).content).to eq(ai_text)
      expect(post_message(person, { content: ai_text }).content).to eq('Use Clínica Teste no campo.')
    end

    it 'goes as written also in a message of type template' do
      message = post_message(bot, { content: 'Use {{account.name}} ![a](https://example.com/a.png)', message_type: 'template' })

      expect(message.content).to eq('Use {{account.name}} [a](https://example.com/a.png)')
    end

    it 'keeps the rendering of a template only in a WhatsApp inbox' do
      params = { content: ai_text, template_params: { name: 'x' } }
      channel = create(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false)
      thread = create(:conversation, account: account, inbox: channel.inbox)

      expect(post_message(bot, params).content).to eq(ai_text)
      expect(Messages::MessageBuilder.new(bot, thread, ActionController::Parameters.new(params)).perform.content)
        .to eq('Use Clínica Teste no campo.')
    end

    it 'goes as written also in the body of an email' do
      email_inbox = create(:inbox, account: account, channel: create(:channel_email, account: account))
      thread = create(:conversation, account: account, inbox: email_inbox, contact: contact)
      params = ActionController::Parameters.new(content: 'Use {{account.name}} ![a](https://example.com/a.png)')

      email = Messages::MessageBuilder.new(bot, thread, params).perform.content_attributes[:email]

      expect(email.dig(:text_content, :full)).to eq('Use {{account.name}} [a](https://example.com/a.png)')
      expect(email.dig(:html_content, :full)).to include('{{account.name}}')
      expect(email.dig(:html_content, :full)).not_to include('<img')
    end

    it 'goes as written through the MCP tools' do
      bot_inbox = create(:inbox, account: account)
      create(:agent_bot_inbox, agent_bot: bot, inbox: bot_inbox)
      thread = create(:conversation, account: account, inbox: bot_inbox, contact: contact, status: :pending)

      Mcp::Tools.new(bot).call('send_message', { 'conversation_id' => thread.display_id, 'content' => ai_text })

      expect(thread.messages.outgoing.last.content).to eq(ai_text)
    end

    it 'goes as written through Captain' do
      processor = Integrations::Captain::ProcessorService.new(event_name: 'message.created', hook: nil, event_data: {})

      processor.send(:create_conversation, conversation.messages.incoming.last, { content: ai_text })

      expect(conversation.messages.outgoing.last.content).to eq(ai_text)
    end
  end

  describe 'a name that looks like a variable' do
    let(:contact) { create(:contact, account: account, name: '{{account.name}} {% if true %}x{% endif %}') }

    it 'is written as it is in an automated message' do
      text = Crm::Followups::Template.render('Olá {{contact.name}}, aqui é da {{inbox.name}}.', conversation)
      Crm::Outbound.enqueue(conversation: conversation, content: text, source_type: 'test')

      sent = sent_to_customer.sole
      expect(sent).to include('account.name', 'if true', inbox.name)
      expect(sent).not_to include('Clínica Teste')
    end

    it 'is written as it is in a message of the chatbot' do
      conversation.contact.update!(custom_attributes: { 'cidade' => '{{account.name}}' })

      text = Crm::Chatbots::Template.render('Cidade: {{contact.custom.cidade}}', conversation)
      Crm::Outbound.enqueue(conversation: conversation, content: text, source_type: 'test')

      expect(sent_to_customer.sole).to include('account.name')
    end
  end
end
