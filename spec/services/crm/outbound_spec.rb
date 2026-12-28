require 'rails_helper'

RSpec.describe Crm::Outbound do
  include ActiveJob::TestHelper

  let(:now) { Time.utc(2026, 12, 16, 12, 0, 0) }
  let(:conversation) { create(:conversation) }
  let(:inbox) { conversation.inbox }
  let(:agent) { create(:user, account: conversation.account, role: :agent) }
  let(:long_text) { "#{'Primeira parte da mensagem com bastante texto. ' * 2}\n\n#{'Segunda parte também longa o bastante aqui. ' * 2}" }

  around { |example| travel_to(now) { example.run } }

  describe '.enqueue' do
    it 'queues one bubble due now when the inbox has no guard' do
      rows = nil
      expect do
        rows = described_class.enqueue(conversation: conversation, content: 'Oi!', source_type: 'followup', source_id: 9, sender: agent)
      end.to have_enqueued_job(Crm::OutboundDeliveryJob).exactly(:once)

      expect(rows.size).to eq(1)
      expect(rows.first).to have_attributes(
        status: 'queued', content: 'Oi!', bubble_index: 0, source_type: 'followup', source_id: 9,
        account_id: conversation.account_id, inbox_id: inbox.id, sender: agent, scheduled_at: now
      )
    end

    it 'splits into bubbles even when the guard is off, all due now and in order' do
      create(:crm_send_guard, inbox: inbox, enabled: false, max_bubble_chars: 100, min_interval_seconds: 600)

      rows = described_class.enqueue(conversation: conversation, content: long_text, source_type: 'campaign')

      expect(rows.map(&:bubble_index)).to eq([0, 1])
      expect(rows.map(&:scheduled_at)).to eq([now, now])
      expect(rows.map(&:content).join("\n\n")).to eq(long_text.strip.gsub(/ +\n/, "\n").gsub(/\s+\n\n/, "\n\n"))
    end

    it 'splits what Instagram would refuse for being too long' do
      instagram = create(:conversation, inbox: create(:channel_instagram, account: conversation.account).inbox, account: conversation.account)
      rows = described_class.enqueue(conversation: instagram, content: 'ação ' * 200, source_type: 'campaign')

      expect(rows.size).to eq(2)
      expect(rows.map { |row| row.content.bytesize }).to all(be <= 1000)
    end

    it 'spaces bubbles with an enabled guard and schedules each delivery at its time' do
      create(:crm_send_guard, inbox: inbox, max_bubble_chars: 100, min_interval_seconds: 45)

      rows = described_class.enqueue(conversation: conversation, content: long_text, source_type: 'ai_agent')

      expect(rows.map(&:scheduled_at)).to eq([now, now + 45.seconds])
      rows.each do |row|
        expect(Crm::OutboundDeliveryJob).to have_been_enqueued.with(row.id).at(row.scheduled_at)
      end
    end

    it 'places a new enqueue after what is already queued in the inbox' do
      create(:crm_send_guard, inbox: inbox, min_interval_seconds: 60)
      other_conversation = create(:conversation, account: conversation.account, inbox: inbox)
      described_class.enqueue(conversation: other_conversation, content: 'Primeiro', source_type: 'campaign')

      rows = described_class.enqueue(conversation: conversation, content: 'Segundo', source_type: 'campaign')

      expect(rows.first.scheduled_at).to eq(now + 60.seconds)
    end

    it 'keeps the options of a menu in the last bubble' do
      create(:crm_send_guard, inbox: inbox, enabled: false, max_bubble_chars: 100)
      menu = { 'content_type' => 'input_select', 'items' => [{ 'title' => 'Vendas', 'value' => 'Vendas' }] }

      rows = described_class.enqueue(conversation: conversation, content: long_text, source_type: 'chatbot', payload: menu)
      expect(rows.map(&:payload)).to eq([{}, menu])
    end

    it 'returns nothing for blank content' do
      expect(described_class.enqueue(conversation: conversation, content: '  ', source_type: 'test')).to eq([])
      expect(CrmOutboundMessage.count).to eq(0)
    end

    it 'refuses unknown source types' do
      expect { described_class.enqueue(conversation: conversation, content: 'Oi', source_type: 'spam') }
        .to raise_error(ArgumentError, /source_type/)
    end
  end

  describe '.cancel' do
    it 'cancels only queued bubbles of the source' do
      queued = create(:crm_outbound_message, conversation: conversation, source_type: 'followup', source_id: 1)
      sent = create(:crm_outbound_message, conversation: conversation, source_type: 'followup', source_id: 1, status: :sent, sent_at: now)
      other = create(:crm_outbound_message, conversation: conversation, source_type: 'followup', source_id: 2)
      other_type = create(:crm_outbound_message, conversation: conversation, source_type: 'campaign', source_id: 1)

      expect(described_class.cancel(source_type: 'followup', source_id: 1)).to eq(1)

      expect(queued.reload).to be_cancelled
      expect(sent.reload).to be_sent
      expect(other.reload).to be_queued
      expect(other_type.reload).to be_queued
    end

    it 'can be limited to one conversation' do
      mine = create(:crm_outbound_message, conversation: conversation, source_type: 'campaign', source_id: 5)
      theirs = create(:crm_outbound_message, source_type: 'campaign', source_id: 5)

      described_class.cancel(source_type: :campaign, source_id: 5, conversation: conversation)

      expect(mine.reload).to be_cancelled
      expect(theirs.reload).to be_queued
    end
  end

  describe 'files and WhatsApp templates' do
    let(:conversation) { create(:conversation) }

    it 'queues a file without text in one bubble' do
      rows = described_class.enqueue(conversation: conversation, content: '', source_type: 'chatbot', payload: { attachment: { blob_id: 7 } })
      expect(rows.map { |row| [row.content, row.payload] }).to eq([['', { 'attachment' => { 'blob_id' => 7 } }]])
    end

    it 'never splits a template' do
      create(:crm_send_guard, inbox: conversation.inbox, enabled: false, max_bubble_chars: 80)
      text = "Oi.\n\n#{'Seu pedido saiu. ' * 10}"
      payload = { 'template_params' => { 'name' => 'oi' } }
      rows = described_class.enqueue(conversation: conversation, content: text, source_type: 'chatbot', payload: payload)
      expect(rows.map(&:content)).to eq([text])
    end
  end
end
