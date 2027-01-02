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

    def post_message(sender, params, to: conversation)
      Messages::MessageBuilder.new(sender, to, ActionController::Parameters.new(params)).perform
    end

    it 'goes as written through the API, while a person still fills variables' do
      expect(post_message(bot, { content: ai_text }).content).to eq(ai_text)
      expect(post_message(person, { content: ai_text }).content).to eq('Use Clínica Teste no campo.')
    end

    it 'goes as written also in a message of type template' do
      message = post_message(bot, { content: 'Use {{account.name}} ![a](https://example.com/a.png)', message_type: 'template' })

      expect(message.content).to eq('Use {{account.name}} [a](https://example.com/a.png)')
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

    describe 'in a WhatsApp template' do
      let(:channel) { create(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false) }
      let(:thread) { create(:conversation, account: account, inbox: channel.inbox, contact: contact, assignee: nil) }
      let(:template_text) { 'Your package has been shipped. It will be delivered in {{1}} business days.' }
      let(:filled) { 'Use Clínica Teste no campo.' }

      def template(value, **details)
        { name: 'sample_shipping_confirmation', language: 'en_US', processed_params: { body: { '1' => value } } }.merge(details)
      end

      def values(message)
        message.additional_attributes.dig('template_params', 'processed_params')
      end

      it 'sends the values as written, while a person still fills variables' do
        params = { content: template_text.sub('{{1}}', '3'), template_params: template(ai_text) }

        expect(values(post_message(bot, params, to: thread))).to eq('body' => { '1' => ai_text })
        expect(values(post_message(person, params, to: thread))).to eq('body' => { '1' => filled })
      end

      it 'keeps the text as written, while a person still fills variables' do
        params = { content: ai_text, template_params: template('3') }

        expect(post_message(bot, params, to: thread).content).to eq(ai_text)
        expect(post_message(person, params, to: thread).content).to eq(filled)
      end

      it 'puts the values as written in the text of the template', :aggregate_failures do
        params = { content: "#{template_text} {{contact.name}}", template_params: template(ai_text, content_mode: 'raw_template') }
        message = post_message(bot, params, to: thread)

        expect(message.content).to eq("#{template_text.sub('{{1}}', ai_text)} {{contact.name}}")
        expect(message.additional_attributes['template_params']).to include('content_mode' => 'rendered',
                                                                            'processed_params' => { 'body' => { '1' => ai_text } })
        expect(message.template_preview['body']).to eq(template_text.sub('{{1}}', ai_text))
        expect(post_message(person, params, to: thread).content).to eq("#{template_text.sub('{{1}}', filled)} Bia Souza")
      end

      it 'keeps an image as a link in what the conversation shows, with the values as written', :aggregate_failures do
        shown = template_text.sub('{{1}}', '[foto](https://example.com/a.png)')

        ['![foto](https://example.com/a.png)', '!<[foto](https://example.com/a.png)'].each do |value|
          message = post_message(bot, { content: template_text, template_params: template(value, content_mode: 'raw_template') }, to: thread)

          expect(values(message)).to eq('body' => { '1' => value })
          expect([message.content, message.template_preview['body']]).to all(eq(shown))
        end
      end

      it 'goes to WhatsApp with the values as written' do
        value = "#{ai_text} ![foto](https://example.com/a.png)"
        sent_values = [{ 'type' => 'text', 'text' => value }]
        sent = stub_request(:post, 'https://waba.360dialog.io/v1/messages')
               .with { |request| JSON.parse(request.body).dig('template', 'components', 0, 'parameters') == sent_values }
               .to_return(status: 200, body: { messages: [{ id: 'wamid.1' }] }.to_json, headers: { 'content-type' => 'application/json' })
        message = post_message(bot, { content: template_text, template_params: template(value, content_mode: 'raw_template') }, to: thread)

        Whatsapp::SendOnWhatsappService.new(message: message).perform

        expect(sent).to have_been_requested
      end

      it 'is so for a message of type template and for one posted in the name of a bot' do
        params = { content: template_text.sub('{{1}}', '3'), template_params: template(ai_text) }
        messages = [post_message(bot, params.merge(message_type: 'template'), to: thread),
                    post_message(person, params.merge(sender_type: 'AgentBot', sender_id: bot.id), to: thread)]

        expect(messages.map { |message| values(message) }).to all(eq('body' => { '1' => ai_text }))
      end

      it 'still fills variables in a message of type template posted by a person' do
        params = { content: template_text.sub('{{1}}', '3'), template_params: template(ai_text), message_type: 'template' }
        messages = [post_message(person, params, to: thread),
                    post_message(person, params.merge(sender_type: 'AgentBot', sender_id: bot.id), to: thread)]

        expect(messages.map { |message| values(message) }).to all(eq('body' => { '1' => filled }))
      end

      it 'is so for what a chatbot integration sends' do
        processor = Integrations::Dialogflow::ProcessorService.new(event_name: 'message.created', hook: nil, event_data: {})
        incoming = create(:message, account: account, inbox: channel.inbox, conversation: thread, message_type: :incoming, sender: contact)
        payload = { 'content' => ai_text, 'additional_attributes' => { 'template_params' => template(ai_text).deep_stringify_keys } }

        processor.send(:create_conversation, incoming, payload)

        expect(thread.messages.outgoing.last).to have_attributes(content: ai_text)
        expect(values(thread.messages.outgoing.last)).to eq('body' => { '1' => ai_text })
      end

      it 'is so in a Twilio WhatsApp inbox and in an inbox without templates', :aggregate_failures do
        params = { content: ai_text, template_params: { name: 'x', processed_params: { '1' => ai_text } } }

        [create(:channel_twilio_sms, :whatsapp, account: account).inbox, inbox].each do |other|
          other_thread = create(:conversation, account: account, inbox: other, contact: contact)

          expect(post_message(bot, params, to: other_thread)).to have_attributes(content: ai_text)
          expect(values(other_thread.messages.last)).to eq('1' => ai_text)
          expect(values(post_message(person, params, to: other_thread))).to eq('1' => filled)
        end
      end

      it 'is so in the queue of automated messages when an AI wrote the values', :aggregate_failures do
        payload = { 'template_params' => template(ai_text, content_mode: 'raw_template').deep_stringify_keys }
        Crm::Outbound.enqueue(conversation: thread, content: template_text, source_type: 'test', payload: payload, machine_written: true)
        Crm::Outbound.enqueue(conversation: thread, content: template_text, source_type: 'test', source_id: 'person', payload: payload)
        3.times { perform_enqueued_jobs(only: [Crm::OutboundDeliveryJob]) }

        expect(thread.messages.outgoing.order(:id).map { |message| values(message) })
          .to eq([{ 'body' => { '1' => ai_text } }, { 'body' => { '1' => filled } }])
        expect(thread.messages.outgoing.order(:id).pluck(:content))
          .to eq([template_text.sub('{{1}}', ai_text), template_text.sub('{{1}}', filled)])
      end

      # Its address comes with the values: the conversation loads it only when asked.
      describe 'with media in the title' do
        let(:params) do
          { content: 'Olá', template_params: { name: 'aviso_com_imagem', language: 'pt_BR',
                                               processed_params: { header: { 'media_url' => 'https://example.com/a.jpg', 'media_type' => 'image' } } } }
        end

        before do
          channel.update!(message_templates: [{ 'name' => 'aviso_com_imagem', 'language' => 'pt_BR', 'status' => 'APPROVED', 'components' => [
                            { 'type' => 'HEADER', 'format' => 'IMAGE' }, { 'type' => 'BODY', 'text' => 'Olá' }
                          ] }])
        end

        def shown
          { 'type' => 'image', 'url' => 'https://example.com/a.jpg' }
        end

        def waiting
          shown.merge('load' => 'click')
        end

        def titles(messages)
          messages.map { |message| Message.find(message.id).template_preview['header'] }
        end

        it 'waits for a click in what a bot sends, with the values as written', :aggregate_failures do
          messages = [post_message(bot, params, to: thread), post_message(bot, params.merge(message_type: 'template'), to: thread),
                      post_message(person, params.merge(sender_type: 'AgentBot', sender_id: bot.id), to: thread)]

          expect(titles(messages)).to all(eq(waiting))
          expect(messages.map { |message| values(message) }).to all(eq('header' => params.dig(:template_params, :processed_params, :header)))
        end

        it 'is shown right away in what a person or an automation sends' do
          messages = [post_message(person, params, to: thread), post_message(person, params.merge(message_type: 'template'), to: thread),
                      Messages::MessageBuilder.new(nil, thread, params.merge(private: false, content_attributes: { automation_rule_id: 1 })).perform]

          expect(titles(messages)).to all(eq(shown))
        end

        it 'waits for a click in what a chatbot integration sends' do
          processor = Integrations::Dialogflow::ProcessorService.new(event_name: 'message.created', hook: nil, event_data: {})
          incoming = create(:message, account: account, inbox: channel.inbox, conversation: thread, message_type: :incoming, sender: contact)
          payload = { 'content' => 'Olá', 'additional_attributes' => { 'template_params' => params[:template_params].deep_stringify_keys } }

          processor.send(:create_conversation, incoming, payload)

          expect(titles([thread.messages.outgoing.last])).to eq([waiting])
        end

        it 'waits for a click in the queue of automated messages only when an AI wrote the values' do
          payload = { 'template_params' => params[:template_params].deep_stringify_keys }
          Crm::Outbound.enqueue(conversation: thread, content: 'Olá', source_type: 'test', payload: payload, machine_written: true)
          Crm::Outbound.enqueue(conversation: thread, content: 'Olá', source_type: 'test', source_id: 'person', payload: payload)
          3.times { perform_enqueued_jobs(only: [Crm::OutboundDeliveryJob]) }

          expect(titles(thread.messages.outgoing.order(:id))).to eq([waiting, shown])
        end
      end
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
