require 'rails_helper'

# What the customer is told when they keep writing after the AI passed the conversation to the team.
RSpec.describe Crm::AiAgents::StillWaiting do
  include ActiveJob::TestHelper

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:inbox) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false,
                              validate_provider_config: false).inbox.tap { |item| item.update!(timezone: 'America/Sao_Paulo') }
  end
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:agent) { create(:crm_ai_agent, account: account, name: 'Luna') }
  let(:reason) { 'requested_by_ai' }
  let!(:handoff) do
    CrmAiHandoff.create!(account: account, conversation: conversation, crm_ai_agent: agent, reason: reason, status: 'open',
                         created_at: 10.minutes.ago)
  end
  let(:here) { I18n.t('crm_ai_agents.still_waiting.here', locale: :pt_BR) }

  before { agent.crm_ai_agent_inboxes.create!(inbox: inbox) }

  def customer_says(text)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                     sender: conversation.contact, content: text)
  end

  def run_job(message)
    perform_enqueued_jobs(only: Crm::OutboundDeliveryJob) { Crm::AiAgents::MessageJob.perform_now(message.id) }
  end

  def notices
    CrmOutboundMessage.where(conversation: conversation, source_type: 'ai_handoff')
  end

  it 'tells the customer the conversation was already passed to a person, without calling the model' do
    allow(Crm::Ai::Client).to receive(:new)

    run_job(customer_says('Alguém pode ver?'))

    expect(notices.map { |row| [row.content, row.status] }).to eq([[here, 'sent']])
    expect(conversation.messages.outgoing.last).to have_attributes(content: here, sender: agent.agent_bot)
    expect(Crm::Ai::Client).not_to have_received(:new)
    expect(handoff.reload.status).to eq('open')
  end

  it 'keeps the customer counting as waiting' do
    message = customer_says('Alguém pode ver?')
    since = conversation.reload.waiting_since

    run_job(message)

    expect(since).to be_present
    expect(conversation.reload.waiting_since).to eq(since)
    expect(account.conversations.unattended).to include(conversation)
    expect(Conversations::WaitingForReply.since(account.conversations.unattended)).to eq([message.reload.created_at])
    expect(conversation.push_event_data[:waiting_for_reply]).to be(true)
  end

  it 'says nothing to an "ok" right after telling the conversation was passed on' do
    handoff.update!(created_at: 1.minute.ago)

    run_job(customer_says('Ok, obrigado'))

    expect(notices).to be_empty
  end

  it 'says nothing once somebody has the conversation, without having attended the alert' do
    conversation.update!(assignee: create(:user, account: account))

    run_job(customer_says('Oi'))

    expect(notices).to be_empty
  end

  it 'still tells them while it is with the person the agent passes to' do
    person = create(:user, account: account)
    agent.update!(handoff_assignee_id: person.id)
    conversation.update!(assignee: person)

    run_job(customer_says('Oi'))

    expect(notices.count).to eq(1)
  end

  it 'drops a notice still waiting when somebody is chosen for the conversation' do
    described_class.new(customer_says('Oi')).perform
    conversation.update!(assignee: create(:user, account: account))

    perform_enqueued_jobs(only: Crm::OutboundDeliveryJob)

    expect(notices.map { |row| [row.status, row.error_code] }).to eq([%w[skipped human_took_over]])
  end

  it 'says it once while they insist, and again half an hour later' do
    run_job(customer_says('Oi'))
    run_job(customer_says('Alguém?'))
    expect(notices.count).to eq(1)

    travel 31.minutes do
      run_job(customer_says('Ainda estou aqui'))
    end
    expect(notices.count).to eq(2)
  end

  it 'says when the team is back while nobody is there' do
    travel_to ActiveSupport::TimeZone['America/Sao_Paulo'].local(2026, 12, 25, 10) do
      inbox.update!(auto_reply_settings: { away_message: 'Recesso.',
                                           periods: [{ starts_at: '2026-12-24T18:00', ends_at: '2026-12-26T08:00' }] })
      handoff.update!(created_at: 10.minutes.ago)
      run_job(customer_says('Oi?'))
    end

    expect(notices.pluck(:content)).to eq([I18n.t('crm_ai_agents.still_waiting.away_until', locale: :pt_BR, until: '26/12 às 08:00')])
  end

  it 'has no date to give when the team is away with no time to return' do
    inbox.update!(auto_reply_settings: { away_now: true })

    run_job(customer_says('Oi?'))

    expect(notices.pluck(:content)).to eq([I18n.t('crm_ai_agents.still_waiting.away', locale: :pt_BR)])
  end

  it 'says nothing for the message that was there before the conversation was passed on' do
    message = customer_says('Quero cancelar')
    handoff.update!(created_at: 1.second.from_now)

    run_job(message)

    expect(notices).to be_empty
  end

  it 'says nothing once a person attended the conversation' do
    handoff.acknowledge!(create(:user, account: account))

    run_job(customer_says('Oi'))

    expect(notices).to be_empty
  end

  it 'says nothing after the team answered from the phone, which leaves the alert open' do
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, sender: nil,
                     content: 'Já vi', content_attributes: { external_echo: true })

    run_job(customer_says('Obrigado'))

    expect(notices).to be_empty
  end

  it 'says nothing in a resolved conversation' do
    message = customer_says('Oi')
    conversation.update!(status: :resolved)

    described_class.new(message).perform

    expect(notices).to be_empty
  end

  it 'says nothing to a contact the AI must not answer' do
    message = customer_says('Oi')
    CrmContactAiBlock.create!(account: account, contact: conversation.contact)

    run_job(message)

    expect(notices).to be_empty
  end

  it 'drops a notice still waiting when a person takes the conversation' do
    message = customer_says('Oi')
    described_class.new(message).perform
    handoff.acknowledge!(create(:user, account: account))

    perform_enqueued_jobs(only: Crm::OutboundDeliveryJob)

    expect(notices.map { |row| [row.status, row.error_code] }).to eq([%w[skipped human_took_over]])
  end

  context 'when the AI suspected spam' do
    let(:reason) { 'possible_spam' }

    it 'sends nothing' do
      run_job(customer_says('Promoção!'))

      expect(notices).to be_empty
    end
  end
end
