require 'rails_helper'

RSpec.describe Messages::DetailsBuilder do
  let(:account) { create(:account) }
  let(:whatsapp_channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end
  let(:whatsapp_inbox) { whatsapp_channel.inbox }
  let(:conversation) { create(:conversation, account: account, inbox: whatsapp_inbox) }
  let(:agent) { create(:user, account: account) }

  def details(message)
    described_class.new(message.reload).perform
  end

  def outgoing(**attrs)
    create(:message, account: account, inbox: whatsapp_inbox, conversation: conversation, message_type: :outgoing, sender: agent, **attrs)
  end

  # Mensagem de antes da tabela message_status_events: sem horários guardados.
  def old_message(**attrs)
    outgoing(**attrs).tap { |message| message.status_events.delete_all }
  end

  it 'shows ids, channel, author and creation date of a message sent by an agent' do
    message = old_message(source_id: 'wamid.TESTE123', status: :delivered)

    result = details(message)

    expect(result).to include(id: message.id, conversation_id: conversation.display_id, source_id: 'wamid.TESTE123',
                              status: 'delivered', private: false, edited: false, deleted: false)
    expect(result[:channel]).to eq(type: 'Channel::Whatsapp', provider: 'whatsapp_cloud', inbox_id: whatsapp_inbox.id,
                                   inbox_name: whatsapp_inbox.name)
    expect(result[:author]).to include(kind: 'agent', name: agent.available_name, id: agent.id, via: nil)
    expect(result[:timeline]).to eq([{ key: 'created', at: message.created_at.to_i },
                                     { key: 'sent_to_platform', at: nil },
                                     { key: 'delivered', at: nil }])
  end

  it 'is sending while the platform has not returned an id' do
    result = details(outgoing(source_id: nil))

    expect(result[:status]).to eq('sending')
    expect(result[:timeline].pluck(:key)).to eq(['created'])
  end

  it 'shows the external error only when the message failed' do
    message = outgoing(status: :failed, content_attributes: { external_error: '131047: Fora da janela de 24 horas' })

    result = details(message)

    expect(result).to include(status: 'failed', external_error: '131047: Fora da janela de 24 horas')
    expect(result[:timeline].pluck(:key)).to eq(%w[created failed])
  end

  it 'marks read messages without inventing the time' do
    result = details(old_message(source_id: 'wamid.LIDA', status: :read))

    expect(result[:status]).to eq('read')
    expect(result[:timeline].last).to eq(key: 'read', at: nil)
  end

  it 'treats incoming messages as received from the contact' do
    contact = conversation.contact
    message = create(:message, account: account, inbox: whatsapp_inbox, conversation: conversation, message_type: :incoming,
                               sender: contact, source_id: 'wamid.ENTRADA')

    result = details(message)

    expect(result[:status]).to eq('received')
    expect(result[:author]).to include(kind: 'contact', name: contact.name)
    expect(result[:timeline]).to eq([{ key: 'received', at: message.created_at.to_i }])
  end

  it 'shows the ad behind a message that came from one, and nothing for other messages' do
    referral = { 'source_id' => '120000000000000009', 'source_type' => 'ad', 'headline' => '[TESTE] Anúncio',
                 'source_url' => 'https://www.facebook.com/teste', 'ctwa_clid' => 'ARTESTE' }
    from_ad = create(:message, account: account, inbox: whatsapp_inbox, conversation: conversation, message_type: :incoming,
                               content_attributes: { referral: referral })

    expect(details(from_ad)[:ad]).to include(platform: 'facebook', kind: 'ad', source_id: '120000000000000009',
                                             headline: '[TESTE] Anúncio', ctwa_clid: 'ARTESTE')
    expect(details(outgoing)[:ad]).to be_nil
  end

  it 'treats private notes as notes' do
    result = details(outgoing(private: true))

    expect(result[:status]).to eq('note')
    expect(result[:timeline].pluck(:key)).to eq(['created'])
  end

  it 'has no sending state on channels without an external platform' do
    api_inbox = create(:inbox, account: account, channel: create(:channel_api, account: account))
    api_conversation = create(:conversation, account: account, inbox: api_inbox)
    message = create(:message, account: account, inbox: api_inbox, conversation: api_conversation, message_type: :outgoing, sender: agent)

    expect(details(message)[:status]).to eq('sent')
  end

  it 'names the AI agent behind an agent bot' do
    ai_agent = create(:crm_ai_agent, account: account, name: 'Assistente de Vendas')
    message = outgoing(sender: ai_agent.reload.agent_bot)

    expect(details(message)[:author]).to include(kind: 'ai', name: 'Assistente de Vendas')
  end

  it 'shows a plain agent bot as a bot' do
    bot = create(:agent_bot, account: account, name: 'Robô de Teste')

    expect(details(outgoing(sender: bot))[:author]).to include(kind: 'bot', name: 'Robô de Teste')
  end

  it 'shows the automation rule that sent the message' do
    rule = create(:automation_rule, account: account, name: 'Boas-vindas')
    message = outgoing(sender: nil, content_attributes: { automation_rule_id: rule.id })

    expect(details(message)[:author]).to include(kind: 'automation', name: 'Boas-vindas')
  end

  it 'tells when the message left through a CRM follow-up' do
    outbound = create(:crm_outbound_message, conversation: conversation, source_type: 'followup')
    message = outgoing(content_attributes: { crm_outbound_id: outbound.id })

    expect(details(message)[:author]).to include(kind: 'agent', via: 'followup')
  end

  it 'flags edited and deleted messages' do
    edited = old_message(content_attributes: { is_edited: true, previous_content: 'antes' })
    deleted = old_message(content_attributes: { deleted: true })

    expect(details(edited)).to include(edited: true, deleted: false)
    expect(details(edited)[:timeline].last).to eq(key: 'edited', at: nil)
    expect(details(deleted)).to include(deleted: true)
    expect(details(deleted)[:timeline].pluck(:key)).to eq(%w[created deleted])
  end

  describe 'recorded times' do
    let(:created_at) { Time.zone.parse('2026-12-17 10:00:00') }

    it 'fills each step with the time it happened' do
      message = travel_to(created_at) { outgoing(source_id: nil) }
      travel_to(created_at + 2.seconds) { message.update!(source_id: 'wamid.TEMPO') }
      travel_to(created_at + 5.seconds) { message.update!(status: :delivered) }
      travel_to(created_at + 60.seconds) { message.update!(status: :read) }

      expect(details(message)[:timeline]).to eq([{ key: 'created', at: created_at.to_i },
                                                 { key: 'sent_to_platform', at: (created_at + 2.seconds).to_i },
                                                 { key: 'delivered', at: (created_at + 5.seconds).to_i },
                                                 { key: 'read', at: (created_at + 60.seconds).to_i }])
    end

    it 'keeps "not recorded" for steps skipped by the platform' do
      message = travel_to(created_at) { outgoing(source_id: 'wamid.PULOU') }
      travel_to(created_at + 30.seconds) { message.update!(status: :read) }

      expect(details(message)[:timeline].last(2)).to eq([{ key: 'delivered', at: nil },
                                                         { key: 'read', at: (created_at + 30.seconds).to_i }])
    end

    it 'shows the latest failure after a retry' do
      message = travel_to(created_at) { outgoing(source_id: nil) }
      travel_to(created_at + 1.minute) { message.update!(status: :failed) }
      travel_to(created_at + 2.minutes) { message.update!(status: :sent) }
      travel_to(created_at + 3.minutes) { message.update!(status: :failed) }

      expect(details(message)[:timeline].last).to eq(key: 'failed', at: (created_at + 3.minutes).to_i)
    end
  end

  describe 'read by agents' do
    let(:created_at) { Time.zone.parse('2026-12-17 10:00:00') }
    let(:colleague) { create(:user, account: account, name: 'Agente Fictício B') }

    def read(user, time)
      ConversationRead.create!(account: account, conversation: conversation, user: user, read_at: time)
    end

    it 'lists the first read of each agent after the message, without its author' do
      message = travel_to(created_at) { outgoing(source_id: 'wamid.LEITURA') }
      read(colleague, created_at - 1.minute)
      read(colleague, created_at + 10.minutes)
      read(colleague, created_at + 20.minutes)
      read(agent, created_at + 5.minutes)

      expect(details(message)[:read_by]).to eq([{ id: colleague.id, name: colleague.available_name,
                                                  at: (created_at + 10.minutes).to_i }])
    end

    it 'shows who read an incoming message, oldest first' do
      message = travel_to(created_at) do
        create(:message, account: account, inbox: whatsapp_inbox, conversation: conversation, message_type: :incoming)
      end
      read(colleague, created_at + 2.minutes)
      read(agent, created_at + 1.minute)

      expect(details(message)[:read_by].pluck(:id)).to eq([agent.id, colleague.id])
    end

    it 'leaves out users who are no longer in the account' do
      message = travel_to(created_at) { outgoing(source_id: 'wamid.SAIU') }
      read(colleague, created_at + 1.minute)
      AccountUser.where(account: account, user: colleague).destroy_all

      expect(details(message)[:read_by]).to eq([])
    end
  end
end
