require 'rails_helper'

# One example for each way a message can leave the account. The ways with their own setup are in the
# spec of the service: campaigns, phone calls, video calls, payment requests, Slack and the AI agents.
RSpec.describe 'Sending to who is in the blacklist' do # rubocop:disable RSpec/DescribeClass
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:contact) { create(:contact, account: account, email: 'ana@example.com') }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact) }
  let(:error) { I18n.t('contact_blacklist.errors.message', locale: account.locale) }

  def block!
    conversation
    ContactBlacklist.add!(contact)
  end

  def notice(kind)
    I18n.t("contact_blacklist.notices.#{kind}", locale: account.locale)
  end

  def delivered
    conversation.messages.where(message_type: [:outgoing, :template], private: false)
  end

  def send_message(**)
    conversation.messages.create({ account: account, inbox: inbox, message_type: :outgoing, content: 'Oi', sender: agent, ** })
  end

  describe 'messages of the conversation' do
    before { block! }

    it 'refuses answers and templates, and tells why', :aggregate_failures do
      expect(send_message.errors.full_messages).to eq([error])
      expect(send_message(message_type: :template)).not_to be_persisted
      expect(send_message(source_id: 'enviado-pelo-app')).not_to be_persisted
      expect(delivered).to be_empty
    end

    it 'takes private notes, activities and what the contact writes', :aggregate_failures do
      expect(send_message(private: true)).to be_persisted
      expect(send_message(message_type: :activity)).to be_persisted
      expect(send_message(message_type: :incoming, sender: contact)).to be_persisted
    end

    it 'answers the API with the reason' do
      create(:inbox_member, inbox: inbox, user: agent)
      expect do
        Messages::MessageBuilder.new(agent, conversation, { content: 'Oi' }).perform
      end.to raise_error(ActiveRecord::RecordInvalid, /#{Regexp.escape(error)}/)
    end

    it 'gives only the reason in Portuguese' do
      account.update!(locale: 'pt_BR')

      I18n.with_locale(:pt_BR) do
        expect { conversation.messages.create!(account: account, inbox: inbox, message_type: :outgoing, content: 'Oi', sender: agent) }
          .to raise_error(ActiveRecord::RecordInvalid, I18n.t('contact_blacklist.errors.message'))
      end
    end

    it 'does not open a new conversation with a message' do
      inbox_of_contact = conversation.contact_inbox
      other = create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: inbox_of_contact)

      expect(other.messages.create(account: account, inbox: inbox, message_type: :outgoing, content: 'Oi', sender: agent)).not_to be_persisted
    end
  end

  describe 'copies of what the team sent outside' do
    let(:inbox) { create(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false).inbox }

    it 'registers what was sent from the phone, without sending it' do
      block!

      expect(send_message(source_id: 'wamid.eco', content_attributes: { external_echo: true })).to be_persisted
      expect(send_message(source_id: 'wamid.eco2')).to be_persisted
      expect(send_message).not_to be_persisted
    end

    it 'fails a message that was waiting when the contact entered the blacklist', :aggregate_failures do
      message = send_message
      block!

      expect { Whatsapp::SendOnWhatsappService.new(message: message).perform }.not_to raise_error

      expect(message.reload).to have_attributes(status: 'failed', external_error: error)
      expect(a_request(:any, /./)).not_to have_been_made
    end
  end

  describe 'emails' do
    let(:inbox) { create(:channel_email, account: account).inbox }

    before { create(:contact, account: account, email: 'bia@example.com').tap { |bia| ContactBlacklist.add!(bia) } }

    it 'refuses a copy to who is in the blacklist, and says which address', :aggregate_failures do
      refused = send_message(content_attributes: { cc_emails: ['bia@example.com'] })

      expect(refused.errors.full_messages.first).to include('bia@example.com')
      expect(send_message(content_attributes: { cc_emails: ['livre@example.com'] })).to be_persisted
    end

    it 'does not deliver a transcript that was waiting', :aggregate_failures do
      send_message
      allow(ConversationReplyMailer).to receive(:delivery_method).and_return(:test)
      mail = ConversationReplyMailer.with(account: account)
      allow_any_instance_of(ConversationReplyMailer).to receive(:smtp_config_set_or_development?).and_return(true) # rubocop:disable RSpec/AnyInstance

      expect { mail.conversation_transcript(conversation, 'bia@example.com').deliver_now }.not_to change(ActionMailer::Base.deliveries, :count)
      expect { mail.conversation_transcript(conversation, 'livre@example.com').deliver_now }.to change(ActionMailer::Base.deliveries, :count).by(1)
    end
  end

  describe 'automatic messages' do
    let(:rule) do
      create(:automation_rule, account: account, actions: [{ action_name: 'send_message', action_params: ['Promoção'] },
                                                           { action_name: 'add_label', action_params: ['vip'] }])
    end

    before { block! }

    it 'skips the message of an automation, runs the rest and tells the team once a day', :aggregate_failures do
      2.times { AutomationRules::ActionService.new(rule, account, conversation).perform }

      expect(delivered).to be_empty
      expect(conversation.reload.label_list).to include('vip')
      expect(conversation.messages.activity.where(content: notice(:automation)).count).to eq(1)
    end

    it 'tells who ran a macro that the message did not go out', :aggregate_failures do
      create(:inbox_member, inbox: inbox, user: agent)
      macro = create(:macro, account: account, actions: [{ action_name: 'send_message', action_params: ['Oi'] },
                                                         { action_name: 'add_private_note', action_params: ['Nota'] }])

      Macros::ExecutionService.new(macro, conversation, agent).perform

      expect(delivered).to be_empty
      expect(conversation.messages.where(private: true).pluck(:content)).to eq(['Nota'])
      expect(conversation.messages.activity.pluck(:content)).to include(notice(:macro))
    end

    it 'does not queue or deliver follow-ups, scheduled messages and campaigns of the funnel', :aggregate_failures do
      rows = Crm::Outbound.enqueue(conversation: conversation, content: 'Oi!', source_type: 'test', source_id: 7, sender: agent)
      expect(rows.first).to have_attributes(status: 'skipped', error_code: 'contact_blacklisted')

      ContactBlacklist.remove!(contact)
      waiting = Crm::Outbound.enqueue(conversation: conversation, content: 'Oi!', source_type: 'test', source_id: 8, sender: agent).first
      ContactBlacklist.add!(contact)
      Crm::OutboundDeliveryJob.perform_now(waiting.id)

      expect(waiting.reload.error_code).to eq('contact_blacklisted')
      expect(delivered).to be_empty
    end

    it 'does not send the satisfaction survey', :aggregate_failures do
      inbox.update!(csat_survey_enabled: true)
      conversation.update!(status: :resolved)
      CsatSurveyService.new(conversation: conversation).perform

      expect(delivered).to be_empty
      expect(conversation.messages.activity.pluck(:content)).to include(notice(:csat))
    end

    it 'does not send the message of the automatic closing', :aggregate_failures do
      account.update!(auto_resolve_message: 'Encerrada por falta de resposta')
      MessageTemplates::Template::AutoResolve.new(conversation: conversation).perform

      expect(delivered).to be_empty
      expect(conversation.messages.activity.pluck(:content)).to include(notice(:auto_resolve))
    end

    it 'does not greet, ask for the email or tell that everybody is away' do
      inbox.update!(greeting_enabled: true, greeting_message: 'Oi!', enable_email_collect: true, working_hours_enabled: true,
                    out_of_office_message: 'Fechado')

      perform_enqueued_jobs(except: Avatar::AvatarFromUrlJob) { send_message(message_type: :incoming, sender: contact) }

      expect(delivered).to be_empty
    end

    it 'sends the transcript of an automation only to who is not in the blacklist', :aggregate_failures do
      service = AutomationRules::ActionService.new(rule, account, conversation)

      expect { service.send(:send_email_transcript, ['ana@example.com,livre@example.com']) }
        .to have_enqueued_mail(ConversationReplyMailer, :conversation_transcript).once
      expect(conversation.messages.activity.pluck(:content)).to include(notice(:transcript))
    end
  end

  describe 'bots' do
    before { create(:agent_bot_inbox, inbox: inbox, agent_bot: create(:agent_bot, account: account)) }

    it 'leaves the conversation with the team', :aggregate_failures do
      ContactBlacklist.add!(contact)
      expect(conversation).to be_open

      conversation.resolved!
      send_message(message_type: :incoming, sender: contact)
      expect(conversation.reload).to be_open
    end

    it 'takes from the bot a conversation that was with it' do
      expect(conversation).to be_pending
      ContactBlacklist.add!(contact)

      send_message(message_type: :incoming, sender: contact)

      expect(conversation.reload).to be_open
    end
  end

  describe 'the transcript asked in the conversation' do
    let(:url) { "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/transcript" }

    it 'is refused with the reason', :aggregate_failures, type: :request do
      create(:inbox_member, inbox: inbox, user: agent)
      block!

      expect { post url, params: { email: 'ana@example.com' }, headers: agent.create_new_auth_token, as: :json }
        .not_to have_enqueued_mail(ConversationReplyMailer, :conversation_transcript)
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to eq(I18n.t('contact_blacklist.errors.transcript'))
    end
  end
end
