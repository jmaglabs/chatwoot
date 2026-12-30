# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AgentNotifications::ConversationNotificationsMailer do
  let(:class_instance) { described_class.new }
  let!(:account) { create(:account) }
  let(:agent) { create(:user, email: 'agent1@example.com', account: account) }
  let(:conversation) { create(:conversation, assignee: agent, account: account) }
  let(:html_name) { '<a href="https://example.com">name</a>' }
  let(:escaped_html_name) { '&lt;a href=&quot;https://example.com&quot;&gt;name&lt;/a&gt;' }
  let(:agent_html_name) { '<b>agent</b>' }
  let(:escaped_agent_html_name) { '&lt;b&gt;agent&lt;/b&gt;' }

  before do
    allow(described_class).to receive(:new).and_return(class_instance)
    allow(class_instance).to receive(:smtp_config_set_or_development?).and_return(true)
  end

  describe 'conversation_creation' do
    let(:mail) { described_class.with(account: account).conversation_creation(conversation, agent, nil).deliver_now }

    it 'renders the subject' do
      expect(mail.subject).to eq("#{agent.available_name}, A new conversation [ID - #{conversation
        .display_id}] has been created in #{conversation.inbox&.sanitized_name}.")
    end

    it 'renders the receiver email' do
      expect(mail.to).to eq([agent.email])
    end

    it 'renders the manage notification preferences footer link' do
      expect(mail.body.encoded).to match('Manage notification preferences')
      expect(mail.body.encoded).to include("/app/accounts/#{account.id}/profile/settings")
    end

    context 'when names contain HTML' do
      before do
        agent.update!(display_name: agent_html_name)
        conversation.inbox.update!(name: html_name)
        conversation.contact.update!(name: html_name)
        create(:message, conversation: conversation, account: account, sender: conversation.contact)
      end

      it 'escapes the agent, inbox and contact names' do
        body = mail.body.decoded

        expect(body).not_to include(html_name)
        expect(body).not_to include(agent_html_name)
        expect(body).to include("Hi #{escaped_agent_html_name}")
        expect(body.scan(escaped_html_name).size).to eq 3
      end
    end

    context 'when a message contains escaped Markdown' do
      before do
        create(:message, conversation: conversation, account: account,
                         content: "See \\[the docs\\]\\(https://example.com/docs\\) \\!\\[\\]\\(https://example.com/p.png\\)\n\nSecond paragraph")
      end

      it 'renders the message as text' do
        body = mail.body.decoded

        expect(body).not_to include('<a href="https://example.com/docs"')
        expect(body).not_to include('<img')
        expect(body).to include('<p>See [the docs](https://example.com/docs) ![](https://example.com/p.png)</p>')
        expect(body).to include('<p>Second paragraph</p>')
      end
    end
  end

  describe 'conversation_assignment' do
    let(:mail) { described_class.with(account: account).conversation_assignment(conversation, agent, nil).deliver_now }

    it 'renders the subject' do
      expect(mail.subject).to eq("#{agent.available_name}, A new conversation [ID - #{conversation.display_id}] has been assigned to you.")
    end

    it 'renders the receiver email' do
      expect(mail.to).to eq([agent.email])
    end

    it 'escapes the agent and contact names' do
      agent.update!(display_name: agent_html_name)
      conversation.contact.update!(name: html_name)
      create(:message, conversation: conversation, account: account, sender: conversation.contact)

      body = mail.body.decoded

      expect(body).not_to include(html_name)
      expect(body).not_to include(agent_html_name)
      expect(body).to include("Hi #{escaped_agent_html_name},")
      expect(body).to include(escaped_html_name)
    end
  end

  describe 'conversation_mention' do
    let(:contact) { create(:contact, name: nil, account: account) }
    let(:another_agent) { create(:user, email: 'agent2@example.com', account: account) }
    let(:message) { create(:message, conversation: conversation, account: account, sender: another_agent) }
    let(:mail) { described_class.with(account: account).conversation_mention(conversation, agent, message).deliver_now }
    let(:contact_inbox) { create(:contact_inbox, account: account, inbox: conversation.inbox) }

    before do
      create(:message, conversation: conversation, account: account, sender: contact)
      create(:message, conversation: conversation, account: account, sender: contact)
      create(:message, conversation: conversation, account: account, sender: contact)
    end

    it 'renders the subject' do
      expect(mail.subject).to eq("#{agent.available_name}, You have been mentioned in conversation [ID - #{conversation.display_id}]")
    end

    it 'renders the receiver email' do
      expect(mail.to).to eq([agent.email])
    end

    it 'renders the senders name' do
      expect(mail.body.encoded).to include("You've been mentioned in a conversation. <b>#{CGI.escapeHTML(another_agent.display_name)}</b> wrote:")
    end

    it 'escapes the agent, sender and contact names' do
      agent.update!(display_name: agent_html_name)
      another_agent.update!(display_name: html_name)
      conversation.contact.update!(name: html_name)

      body = mail.body.decoded

      expect(body).not_to include(html_name)
      expect(body).not_to include(agent_html_name)
      expect(body).to include("Hi #{escaped_agent_html_name},")
      expect(body).to include("<b>#{escaped_html_name}</b> wrote:")
      expect(body.scan(escaped_html_name).size).to eq 5
    end

    it 'renders escaped Markdown in the mentioning message as text' do
      message.update!(content: '\\[the docs\\]\\(https://example.com/docs\\)')

      body = mail.body.decoded

      expect(body).not_to include('<a href="https://example.com/docs"')
      expect(body).to include('<p>[the docs](https://example.com/docs)</p>')
    end

    it 'renders Customer if contacts name not available in the conversation' do
      expect(contact.name).to be_nil
      expect(conversation.recent_messages).not_to be_empty
      expect(mail.body.encoded).to match('Incoming Message')
    end
  end

  describe 'assigned_conversation_new_message' do
    let(:message) { create(:message, conversation: conversation, account: account) }
    let(:mail) { described_class.with(account: account).assigned_conversation_new_message(conversation, agent, message).deliver_now }

    it 'renders the subject' do
      expect(mail.subject).to eq("#{agent.available_name}, New message in your assigned conversation [ID - #{message.conversation.display_id}].")
    end

    it 'renders the receiver email' do
      expect(mail.to).to eq([agent.email])
    end

    it 'will not send email if agent is online' do
      OnlineStatusTracker.update_presence(conversation.account.id, 'User', agent.id)
      expect(mail).to be_nil
    end

    it 'escapes the agent name' do
      agent.update!(display_name: agent_html_name)

      expect(mail.body.decoded).to include("Hi #{escaped_agent_html_name},")
    end
  end

  describe 'participating_conversation_new_message' do
    let(:message) { create(:message, conversation: conversation, account: account) }
    let(:mail) { described_class.with(account: account).participating_conversation_new_message(conversation, agent, message).deliver_now }

    it 'renders the subject' do
      expect(mail.subject).to eq("#{agent.available_name}, New message in your participating conversation [ID - #{message.conversation.display_id}].")
    end

    it 'renders the receiver email' do
      expect(mail.to).to eq([agent.email])
    end

    it 'will not send email if agent is online' do
      OnlineStatusTracker.update_presence(conversation.account.id, 'User', agent.id)
      expect(mail).to be_nil
    end

    it 'escapes the agent name' do
      agent.update!(display_name: agent_html_name)

      expect(mail.body.decoded).to include("Hi #{escaped_agent_html_name},")
    end
  end

  describe 'conversation_reminder' do
    let(:note) { '<b>Ligar</b> & confirmar' }
    let(:reminder) { build(:conversation_reminder, conversation: conversation, user: agent, created_by: agent, note: note) }
    let(:mail) { described_class.with(account: account).conversation_reminder(conversation, agent, reminder).deliver_now }

    it 'renders the subject and receiver' do
      expect(mail.subject).to eq("#{agent.available_name}, reminder for conversation ##{conversation.display_id}")
      expect(mail.to).to eq([agent.email])
    end

    it 'escapes the note in the body' do
      body = mail.body.decoded

      expect(body).to include('&lt;b&gt;Ligar&lt;/b&gt; &amp; confirmar')
      expect(body).not_to include('<b>Ligar</b>')
    end

    it 'uses the fallback text when there is no note' do
      reminder.note = ''

      expect(mail.body.decoded).to include('Pick up this conversation again')
    end

    it 'uses the account locale' do
      account.update!(locale: 'pt_BR')
      reminder.note = 'Retornar contato'

      expect(mail.subject).to eq("#{agent.available_name}, lembrete da conversa ##{conversation.display_id}")
      expect(mail.body.decoded).to include('Há um lembrete para você na conversa')
    end
  end

  describe 'who answers the conversation' do
    let(:actor) { create(:user, name: 'Ana', display_name: '<b>Ana</b>', account: account) }

    it 'invites the person, with escaped text and the link' do
      mail = described_class.with(account: account).conversation_invite(conversation, agent, actor).deliver_now
      body = mail.body.decoded

      expect(mail.subject).to eq("<b>Ana</b> invited you to answer conversation ##{conversation.display_id}")
      expect(mail.to).to eq([agent.email])
      expect(body).to include('&lt;b&gt;Ana&lt;/b&gt; wants you to answer', 'only after accepting the invitation',
                              "/app/accounts/#{account.id}/conversations/#{conversation.display_id}")
      expect(body).not_to include('<b>Ana</b>')
    end

    it 'tells who had it that they go on answering, in the account locale' do
      account.update!(locale: 'pt_BR')
      mail = described_class.with(account: account).conversation_taken_over(conversation, agent, actor).deliver_now

      expect(mail.body.decoded).to include("conversa ##{conversation.display_id}", 'junto')
    end
  end

  describe 'support cases' do
    let(:support_case) do
      SupportCase.create!(conversation: conversation, title: '<b>Preço</b> do atacado', details: 'Confirmar <i>o</i> preço')
    end

    it 'tells about a new case, with its link and escaped text' do
      mail = described_class.with(account: account).support_case_opened(conversation, agent, support_case).deliver_now
      body = mail.body.decoded

      expect(mail.subject).to eq("New case in conversation ##{conversation.display_id}: <b>Preço</b> do atacado")
      expect(mail.to).to eq([agent.email])
      expect(body).to include("/app/accounts/#{account.id}/crm/attendance/cases/#{support_case.id}")
      expect(body).to include('&lt;b&gt;Preço&lt;/b&gt; do atacado', 'Confirmar &lt;i&gt;o&lt;/i&gt; preço')
      expect(body).not_to include('<b>Preço</b>')
    end

    it 'reminds about a case without news, in the account locale' do
      account.update!(locale: 'pt_BR')
      mail = described_class.with(account: account).support_case_stale(conversation, agent, support_case).deliver_now

      expect(mail.subject).to start_with("Caso sem resposta na conversa ##{conversation.display_id}")
      expect(mail.body.decoded).to include('ainda espera a equipe')
    end
  end

  describe 'voice_call_missed' do
    include_context 'with Twilio voice encryption'

    let(:contact) { create(:contact, account: account, name: '<b>Ana</b>') }
    let(:conversation) { create(:conversation, account: account, contact: contact, inbox: create(:channel_twilio_voice, account: account).inbox) }
    let(:call) { create(:twilio_voice_call, inbox: conversation.inbox, conversation: conversation, contact: contact, status: 'missed') }

    it 'tells who called and opens the call in Ligações, with escaped text' do
      mail = described_class.with(account: account).voice_call_missed(conversation, agent, call).deliver_now
      body = mail.body.decoded

      expect(mail.subject).to eq("Missed call ##{call.display_id} in #{conversation.inbox.sanitized_name}")
      expect(mail.to).to eq([agent.email])
      expect(body).to include("/app/accounts/#{account.id}/calls?search=%23#{call.display_id}")
      expect(body).to include("&lt;b&gt;Ana&lt;/b&gt;: Missed call from #{call.from_number}")
    end

    it 'uses the account locale' do
      account.update!(locale: 'pt_BR')
      mail = described_class.with(account: account).voice_call_missed(conversation, agent, call).deliver_now

      expect(mail.subject).to start_with("Ligação perdida ##{call.display_id}")
      expect(mail.body.decoded).to include('esperando alguém retornar', 'Abrir a ligação')
    end
  end
end
