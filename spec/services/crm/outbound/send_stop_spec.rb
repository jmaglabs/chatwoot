require 'rails_helper'

RSpec.describe 'Crm::Outbound with the send stop rules' do # rubocop:disable RSpec/DescribeClass
  include ActiveJob::TestHelper

  let(:now) { Time.utc(2026, 12, 16, 12, 0, 0) }
  let(:conversation) { create(:conversation) }
  let(:account) { conversation.account }
  let(:contact) { conversation.contact }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }

  around { |example| travel_to(now) { example.run } }

  def pause!
    settings = CrmSendSetting.for(account)
    settings.pause(user: admin, reason: 'Teste')
    settings.save!
  end

  def resume!
    settings = CrmSendSetting.for(account)
    settings.resume
    settings.save!
  end

  def enqueue(content = 'Oi! Tudo bem?')
    Crm::Outbound.enqueue(conversation: conversation, content: content, source_type: 'test', source_id: 7, sender: agent)
  end

  def deliver(row)
    Crm::OutboundDeliveryJob.perform_now(row.id)
    row.reload
  end

  describe 'Crm::SendStop.blocked_reason' do
    it 'tells why a conversation cannot get automated messages, pause first' do
      expect(Crm::SendStop.blocked_reason(conversation)).to be_nil
      expect(Crm::SendStop.allowed?(conversation)).to be(true)

      CrmContactOptOut.mark!(contact, reason: 'manual')
      expect(Crm::SendStop.blocked_reason(conversation)).to eq('contact_opted_out')

      pause!
      expect(Crm::SendStop.blocked_reason(conversation)).to eq('account_paused')
      expect(Crm::SendStop.allowed?(conversation)).to be(false)
    end

    it 'does not leak to other accounts' do
      pause!
      CrmContactOptOut.mark!(contact, reason: 'manual')

      expect(Crm::SendStop.blocked_reason(create(:conversation))).to be_nil
    end
  end

  describe 'a customer who stopped marketing on WhatsApp' do
    def enqueue_from(source_type, source_id)
      Crm::Outbound.enqueue(conversation: conversation, content: 'Oi!', source_type: source_type, source_id: source_id).first
    end

    def run_started_by(reason)
      flow = create(:crm_followup_flow, :active, account: account)
      create(:crm_followup_run, flow: flow, account: account, conversation: conversation, start_reason: reason)
    end

    it 'blocks campaigns and the follow-ups they start, and nothing else', :aggregate_failures do
      create(:whatsapp_marketing_preference, contact: contact)

      expect(enqueue_from('campaign', 1)).to have_attributes(status: 'skipped', error_code: 'marketing_opted_out')
      expect(enqueue_from('followup', run_started_by('campaign').id)).to have_attributes(status: 'skipped', error_code: 'marketing_opted_out')
      expect(enqueue_from('test', 1).status).to eq('queued')
    end

    it 'blocks a campaign message that was already in the queue' do
      campaign = create(:crm_campaign, account: account, status: 'running')
      row = enqueue_from('campaign', campaign.id)
      create(:whatsapp_marketing_preference, contact: contact)

      expect(deliver(row)).to have_attributes(status: 'skipped', error_code: 'marketing_opted_out')
    end
  end

  describe 'enqueue' do
    it 'saves skipped bubbles without delivery jobs when the contact opted out' do
      CrmContactOptOut.mark!(contact, reason: 'keyword', keyword: 'SAIR')
      rows = nil

      expect { rows = enqueue }.not_to have_enqueued_job(Crm::OutboundDeliveryJob)

      expect(rows.size).to eq(1)
      expect(rows.first).to have_attributes(status: 'skipped', error_code: 'contact_opted_out', content: 'Oi! Tudo bem?',
                                            source_type: 'test', source_id: 7, scheduled_at: now)
      expect(rows.first).to be_persisted
    end

    it 'saves skipped bubbles when the account is paused, one per bubble' do
      create(:crm_send_guard, inbox: conversation.inbox, max_bubble_chars: 100)
      pause!
      long_text = "#{'Primeira parte da mensagem com bastante texto. ' * 2}\n\n#{'Segunda parte também longa o bastante aqui. ' * 2}"

      rows = nil
      expect { rows = enqueue(long_text) }.not_to have_enqueued_job(Crm::OutboundDeliveryJob)

      expect(rows.map(&:bubble_index)).to eq([0, 1])
      expect(rows.map(&:status).uniq).to eq(['skipped'])
      expect(rows.map(&:error_code).uniq).to eq(['account_paused'])
    end

    it 'does not use the inbox caps with skipped bubbles' do
      create(:crm_send_guard, inbox: conversation.inbox, hourly_cap: 1)
      CrmContactOptOut.mark!(contact, reason: 'manual')
      enqueue

      CrmContactOptOut.remove!(contact)
      rows = enqueue

      expect(rows.first).to have_attributes(status: 'queued', scheduled_at: now)
    end

    it 'queues normally when nothing stops it' do
      expect { enqueue }.to have_enqueued_job(Crm::OutboundDeliveryJob).exactly(:once)
    end
  end

  describe 'delivery' do
    it 'skips a queued bubble when the contact opted out after it was queued' do
      row = enqueue.first
      CrmContactOptOut.mark!(contact, reason: 'keyword', keyword: 'PARAR')

      expect { deliver(row) }.not_to change(Message, :count)
      expect(row).to have_attributes(status: 'skipped', error_code: 'contact_opted_out')
    end

    it 'skips a due bubble while the account is paused and does not resend it after the pause' do
      row = enqueue.first
      pause!

      expect { deliver(row) }.not_to change(Message, :count)
      expect(row).to have_attributes(status: 'skipped', error_code: 'account_paused')

      resume!
      expect { deliver(row) }.not_to change(Message, :count)
      expect(row).to be_skipped
      expect(Crm::OutboundSweepJob.new.perform).to eq([])
    end

    it 'sends bubbles still waiting for their time once the pause is lifted' do
      create(:crm_send_guard, inbox: conversation.inbox, min_interval_seconds: 600)
      create(:crm_outbound_message, conversation: conversation, status: :sent, sent_at: now - 1.minute, scheduled_at: now - 1.minute)
      row = enqueue.first
      expect(row.scheduled_at).to eq(now + 9.minutes)

      pause!
      expect { deliver(row) }.not_to change(Message, :count)
      expect(row).to be_queued

      resume!
      travel 9.minutes
      expect { deliver(row) }.to change(Message, :count).by(1)
      expect(row).to be_sent
    end

    it 'checks the pause before anything else' do
      row = enqueue.first
      pause!
      conversation.contact.update!(blocked: true)

      expect(deliver(row)).to have_attributes(status: 'skipped', error_code: 'account_paused')
    end

    it 'sends normally after the opt-out is removed' do
      CrmContactOptOut.mark!(contact, reason: 'manual')
      CrmContactOptOut.remove!(contact)
      row = enqueue.first

      expect { deliver(row) }.to change(Message, :count).by(1)
    end
  end

  describe 'human agent messages', type: :request do
    it 'are never stopped by the pause or the opt-out' do
      pause!
      CrmContactOptOut.mark!(contact, reason: 'keyword', keyword: 'SAIR')
      create(:inbox_member, user: agent, inbox: conversation.inbox)
      conversation.update!(assignee: agent)

      post "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/messages",
           params: { content: 'Resposta do atendente' }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(conversation.messages.outgoing.last.content).to eq('Resposta do atendente')
      expect(CrmOutboundMessage.count).to eq(0)
    end
  end
end
