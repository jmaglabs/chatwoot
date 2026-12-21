require 'rails_helper'

# Saudação e ausência of an inbox (InboxAutoReplies) in the automatic messages.
RSpec.describe MessageTemplates::HookExecutionService do
  let(:account) { create(:account) }
  let(:inbox) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false,
                              validate_provider_config: false).inbox.tap { |item| item.update!(timezone: 'America/Sao_Paulo') }
  end
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: create(:contact, account: account)) }

  def customer_says(text = 'Oi')
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                     sender: conversation.contact, content: text)
  end

  def templates
    conversation.messages.template.pluck(:content)
  end

  describe 'away message' do
    it 'goes while the inbox is marked as away now, with the away message' do
      inbox.update!(auto_reply_settings: { away_now: true, away_message: 'Estamos de férias até dia 5.' })

      customer_says

      expect(templates).to eq(['Estamos de férias até dia 5.'])
    end

    it 'goes once a day in an away period, with the message of the period' do
      zone = ActiveSupport::TimeZone['America/Sao_Paulo']
      inbox.update!(auto_reply_settings: { away_message: 'Ausentes',
                                           periods: [{ starts_at: '2026-12-24T18:00', ends_at: '2026-12-26T08:00',
                                                       message: 'Recesso de Natal: voltamos dia 26.' }] })

      travel_to zone.local(2026, 12, 25, 10) do
        customer_says
        customer_says('Alguém aí?')
      end

      expect(templates).to eq(['Recesso de Natal: voltamos dia 26.'])
    end

    it 'does not go outside the periods' do
      inbox.update!(auto_reply_settings: { away_message: 'Ausentes',
                                           periods: [{ starts_at: '2020-01-01T00:00', ends_at: '2020-01-02T00:00' }] })

      customer_says

      expect(templates).to be_empty
    end

    context 'when an AI agent answers the conversation' do
      before do
        create(:crm_ai_agent, account: account, name: 'Luna').crm_ai_agent_inboxes.create!(inbox: inbox)
      end

      it 'leaves the notice to the AI' do
        inbox.update!(auto_reply_settings: { away_now: true, away_message: 'Sem atendimento humano agora.' })

        customer_says

        expect(templates).to be_empty
      end

      it 'still sends the away message when the inbox turned "a IA avisa" off' do
        inbox.update!(auto_reply_settings: { away_now: true, away_message: 'Sem atendimento humano agora.', ai_informs: false })

        customer_says

        expect(templates).to eq(['Sem atendimento humano agora.'])
      end

      it 'keeps the out of office message on inboxes without the tab (not WhatsApp)' do
        other = create(:inbox, account: account, channel: create(:channel_api, account: account), timezone: 'America/Sao_Paulo',
                               working_hours_enabled: true, out_of_office_message: 'Fora do expediente.')
        other.working_hours.update_all(closed_all_day: true) # rubocop:disable Rails/SkipsModelValidations
        create(:crm_ai_agent, account: account, name: 'Sol').crm_ai_agent_inboxes.create!(inbox: other)
        talk = create(:conversation, account: account, inbox: other, contact: create(:contact, account: account))

        create(:message, account: account, inbox: other, conversation: talk, message_type: :incoming, sender: talk.contact, content: 'Oi')

        expect(talk.messages.template.pluck(:content)).to eq(['Fora do expediente.'])
        expect(Crm::AiAgents::HumanAway.for(talk)).to be_nil
      end

      it 'still sends it when a person took the conversation' do
        inbox.update!(auto_reply_settings: { away_now: true, away_message: 'Sem atendimento humano agora.' })
        user = create(:user, account: account)
        create(:inbox_member, inbox: inbox, user: user)
        conversation.update!(assignee: user)

        customer_says

        expect(templates).to eq(['Sem atendimento humano agora.'])
      end
    end
  end

  describe 'greeting again after a silence' do
    before { inbox.update!(greeting_enabled: true, greeting_message: 'Olá! Bem-vindo.') }

    it 'goes again when the customer writes after the chosen days' do
      inbox.update!(auto_reply_settings: { greeting_resend_days: 14 })
      travel_to 20.days.ago do
        customer_says
      end
      expect(templates).to eq(['Olá! Bem-vindo.'])

      customer_says('Voltei')

      expect(templates).to eq(['Olá! Bem-vindo.', 'Olá! Bem-vindo.'])
    end

    it 'does not go again before the chosen days, nor without the setting' do
      travel_to 20.days.ago do
        customer_says
      end
      customer_says('Voltei')
      expect(templates).to eq(['Olá! Bem-vindo.'])

      inbox.update!(auto_reply_settings: { greeting_resend_days: 30 })
      customer_says('De novo')
      expect(templates).to eq(['Olá! Bem-vindo.'])
    end
  end
end
