require 'rails_helper'

RSpec.describe Crm::OutboundDeliveryJob do
  include ActiveJob::TestHelper

  let(:now) { Time.utc(2026, 12, 16, 12, 0, 0) }
  let(:conversation) { create(:conversation) }
  let(:inbox) { conversation.inbox }
  let(:agent) { create(:user, account: conversation.account, role: :agent) }

  around { |example| travel_to(now) { example.run } }

  def queued(**attributes)
    create(:crm_outbound_message, { conversation: conversation, scheduled_at: now }.merge(attributes))
  end

  it 'creates the outgoing message and marks the bubble as sent' do
    row = queued(content: 'Olá, tudo bem?', sender: agent)

    expect { described_class.perform_now(row.id) }.to change(conversation.messages.outgoing, :count).by(1)

    message = conversation.messages.outgoing.last
    expect(message).to have_attributes(content: 'Olá, tudo bem?', sender: agent, inbox_id: inbox.id, account_id: conversation.account_id)
    expect(message.content_attributes['crm_outbound_id']).to eq(row.id)
    expect(message.send(:human_response?)).to be(false)
    expect(row.reload).to have_attributes(status: 'sent', sent_at: now, message_id: message.id)
  end

  it 'creates a message with options' do
    items = [{ 'title' => 'Vendas', 'value' => 'Vendas' }]
    described_class.perform_now(queued(content: 'Escolha', payload: { 'content_type' => 'input_select', 'items' => items }).id)

    expect(conversation.messages.outgoing.last).to have_attributes(content_type: 'input_select', items: [include('title' => 'Vendas')])
  end

  it 'drops what a chatbot left in the queue when it stopped' do
    row = queued(source_type: 'chatbot', source_id: 0)
    expect { described_class.perform_now(row.id) }.not_to change(Message, :count)
    expect(row.reload).to have_attributes(status: 'skipped', error_code: 'chatbot_stopped')
  end

  it 'is idempotent' do
    row = queued

    described_class.perform_now(row.id)
    expect { described_class.perform_now(row.id) }.not_to change(Message, :count)
    expect(row.reload).to be_sent
  end

  it 'does nothing for cancelled or missing bubbles' do
    row = queued(status: :cancelled)

    expect { described_class.perform_now(row.id) }.not_to change(Message, :count)
    expect { described_class.perform_now(0) }.not_to raise_error
  end

  it 'leaves a bubble that was moved to later for its newer job' do
    row = queued(scheduled_at: now + 10.minutes)

    expect { described_class.perform_now(row.id) }.not_to change(Message, :count)
    expect(row.reload).to be_queued
  end

  it 'reschedules instead of dropping when the window is now closed' do
    create(:crm_send_guard, inbox: inbox, window_start: '08:00', window_end: '11:00')
    row = queued

    expect { described_class.perform_now(row.id) }.not_to change(Message, :count)

    tomorrow_eight = Time.utc(2026, 12, 17, 8, 0)
    expect(row.reload).to have_attributes(status: 'queued', scheduled_at: tomorrow_eight)
    expect(described_class).to have_been_enqueued.with(row.id).at(tomorrow_eight)
  end

  it 'spaces delayed jobs across conversations from actual delivery, ignoring future reservations' do
    create(:crm_send_guard, inbox: inbox, min_interval_seconds: 60)
    first = queued(scheduled_at: now - 2.minutes)
    other = create(:conversation, account: conversation.account, inbox: inbox)
    second = queued(conversation: other, scheduled_at: now - 1.minute)
    queued(scheduled_at: now + 10.minutes)

    described_class.perform_now(first.id)
    travel 1.second
    described_class.perform_now(second.id)
    expect(first.reload.sent_at).to eq(now)
    expect(second.reload).to have_attributes(status: 'queued', scheduled_at: now + 1.minute)
    travel 59.seconds
    described_class.perform_now(second.id)
    expect(second.reload.sent_at).to eq(now + 1.minute)
  end

  it 'spaces accumulated bubbles when the window opens' do
    create(:crm_send_guard, inbox: inbox, min_interval_seconds: 60, window_start: '13:00', window_end: '18:00')
    first = queued
    second = queued
    described_class.perform_now(first.id)
    described_class.perform_now(second.id)
    travel 1.hour
    described_class.perform_now(first.id)
    travel 2.seconds
    described_class.perform_now(second.id)
    expect(first.reload.sent_at).to eq(now + 1.hour)
    expect(second.reload).to have_attributes(status: 'queued', scheduled_at: now + 61.minutes)
  end

  it 'reschedules when the hourly cap was reached by sent bubbles' do
    create(:crm_send_guard, inbox: inbox, hourly_cap: 1)
    create(:crm_outbound_message, conversation: conversation, status: :sent, sent_at: now - 20.minutes, scheduled_at: now - 20.minutes)
    row = queued

    described_class.perform_now(row.id)

    expect(row.reload).to have_attributes(status: 'queued', scheduled_at: now + 40.minutes)
  end

  it 'delivers right away when the guard is off' do
    create(:crm_send_guard, inbox: inbox, enabled: false, window_start: '08:00', window_end: '11:00', hourly_cap: 1)
    row = queued

    described_class.perform_now(row.id)

    expect(row.reload).to be_sent
  end

  it 'keeps bubbles of a conversation in order' do
    first = queued(bubble_index: 0)
    second = queued(bubble_index: 1)

    described_class.perform_now(second.id)

    expect(second.reload).to have_attributes(status: 'queued', scheduled_at: now + 2.seconds)
    expect(described_class).to have_been_enqueued.with(second.id)

    described_class.perform_now(first.id)
    travel 2.seconds
    described_class.perform_now(second.id)

    expect(conversation.messages.outgoing.order(:id).pluck(:content_attributes).map { |attrs| attrs['crm_outbound_id'] })
      .to eq([first.id, second.id])
  end

  it 'skips when the inbox needs to be reconnected' do
    email_inbox = create(:inbox, :with_email, account: conversation.account)
    email_conversation = create(:conversation, account: conversation.account, inbox: email_inbox)
    row = create(:crm_outbound_message, conversation: email_conversation, scheduled_at: now)
    allow_any_instance_of(Channel::Email).to receive(:reauthorization_required?).and_return(true) # rubocop:disable RSpec/AnyInstance

    described_class.perform_now(row.id)

    expect(row.reload).to have_attributes(status: 'skipped', error_code: 'inbox_disconnected')
  end

  it 'skips when the messaging window of the channel is closed' do
    row = queued
    window = instance_double(Conversations::MessageWindowService, can_reply?: false)
    allow(Conversations::MessageWindowService).to receive(:new).and_return(window)

    expect { described_class.perform_now(row.id) }.not_to change(Message, :count)
    expect(row.reload).to have_attributes(status: 'skipped', error_code: 'messaging_window_closed')
  end

  it 'skips when the contact is blocked' do
    row = queued
    conversation.contact.update!(blocked: true)

    described_class.perform_now(row.id)

    expect(row.reload).to have_attributes(status: 'skipped', error_code: 'contact_blocked')
  end

  it 'marks the bubble as failed when the message cannot be created' do
    row = queued
    allow_any_instance_of(Message).to receive(:save!).and_raise(ActiveRecord::RecordInvalid.new(Message.new)) # rubocop:disable RSpec/AnyInstance

    described_class.perform_now(row.id)

    expect(row.reload).to have_attributes(status: 'failed', error_code: 'message_invalid')
  end

  it 'is removed with its conversation' do
    row = queued

    conversation.destroy!

    expect(CrmOutboundMessage.exists?(row.id)).to be(false)
  end

  describe Crm::OutboundSweepJob do
    it 'delivers queued bubbles overdue by more than a minute' do
      overdue = queued(scheduled_at: now - 2.minutes)
      queued(scheduled_at: now - 30.seconds)
      queued(scheduled_at: now + 5.minutes)
      create(:crm_outbound_message, conversation: conversation, status: :sent, sent_at: now - 1.hour, scheduled_at: now - 1.hour)

      described_class.perform_now

      expect(Crm::OutboundDeliveryJob).to have_been_enqueued.exactly(:once)
      expect(Crm::OutboundDeliveryJob).to have_been_enqueued.with(overdue.id)
    end
  end

  describe Crm::OutboundCleanupJob do
    it 'removes finished bubbles older than 30 days and keeps waiting ones' do
      old_sent = create(:crm_outbound_message, conversation: conversation, status: :sent, sent_at: now, created_at: now - 31.days)
      old_queued = queued(created_at: now - 31.days)
      recent = create(:crm_outbound_message, conversation: conversation, status: :cancelled, created_at: now - 2.days)

      described_class.perform_now

      expect(CrmOutboundMessage.exists?(old_sent.id)).to be(false)
      expect(CrmOutboundMessage.exists?(old_queued.id)).to be(true)
      expect(CrmOutboundMessage.exists?(recent.id)).to be(true)
    end
  end

  describe 'files and WhatsApp templates' do
    let(:blob) do
      ActiveStorage::Blob.create_and_upload!(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
    end

    before { create(:crm_chatbot, account: conversation.account).files.attach(blob) }

    it 'sends the file with the text' do
      described_class.perform_now(queued(content: 'Cardápio', payload: { 'attachment' => { 'blob_id' => blob.id } }).id)

      message = conversation.messages.outgoing.last
      expect(message.content).to eq('Cardápio')
      expect(message.attachments.map { |item| [item.file_type, item.file.blob_id] }).to eq([['image', blob.id]])
    end

    it 'sends a file without text, but not a file of another account', :aggregate_failures do
      row = queued(content: '', payload: { 'attachment' => { 'blob_id' => blob.id } })
      described_class.perform_now(row.id)
      expect(conversation.messages.outgoing.last).to have_attributes(content: nil, attachments: [have_attributes(file_type: 'image')])

      foreign = ActiveStorage::Blob.create_and_upload!(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'x.png')
      create(:crm_chatbot).files.attach(foreign)
      other = queued(content: '', payload: { 'attachment' => { 'blob_id' => foreign.id } })
      expect { described_class.perform_now(other.id) }.not_to change(Message, :count)
      expect(other.reload).to have_attributes(status: 'skipped', error_code: 'media_missing')
    end

    it 'sends a template out of the messaging window, but not a text', :aggregate_failures do
      allow(Conversations::MessageWindowService).to receive(:new).and_return(instance_double(Conversations::MessageWindowService, can_reply?: false))
      template = queued(content: 'Oi', payload: { 'template_params' => { 'name' => 'oi', 'processed_params' => {} } })
      text = queued(content: 'Oi')

      described_class.perform_now(template.id)
      described_class.perform_now(text.id)
      expect(conversation.messages.outgoing.last.additional_attributes['template_params']).to include('name' => 'oi')
      expect(text.reload).to have_attributes(status: 'skipped', error_code: 'messaging_window_closed')
    end
  end
end
