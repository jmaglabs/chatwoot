require 'rails_helper'

RSpec.describe MessageStatusTracking do
  let(:account) { create(:account) }
  let(:whatsapp_channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end
  let(:inbox) { whatsapp_channel.inbox }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }

  def outgoing(**attrs)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, **attrs)
  end

  def events(message)
    message.status_events.reorder(:occurred_at, :id).pluck(:event)
  end

  it 'records nothing for a new message still waiting for the platform' do
    expect(events(outgoing(source_id: nil))).to be_empty
  end

  it 'records the platform id, delivery and read as they arrive' do
    message = outgoing(source_id: nil)

    message.update!(source_id: 'wamid.FAKE1')
    message.update!(status: :delivered)
    message.update!(status: :read)

    expect(events(message)).to eq(%w[sent_to_platform delivered read])
    expect(message.status_events.pluck(:account_id).uniq).to eq([account.id])
  end

  it 'records the status the webhooks send through Messages::StatusUpdateService' do
    message = outgoing(source_id: 'wamid.FAKE7')

    Messages::StatusUpdateService.new(message, 'delivered').perform
    Messages::StatusUpdateService.new(message, 'read').perform

    expect(events(message)).to eq(%w[sent_to_platform delivered read])
  end

  it 'records a message created already accepted by the platform' do
    expect(events(outgoing(source_id: 'wamid.FAKE2'))).to eq(%w[sent_to_platform])
  end

  it 'keeps the error of a failed message' do
    message = outgoing(source_id: nil)

    message.update!(status: :failed, external_error: '131047: Mensagem fictícia fora da janela')

    event = message.status_events.sole
    expect(event).to have_attributes(event: 'failed', external_error: '131047: Mensagem fictícia fora da janela')
  end

  it 'ignores updates that do not change a step' do
    message = outgoing(source_id: 'wamid.FAKE3')

    message.update!(content: 'outro texto')
    message.update!(source_id: 'wamid.FAKE4')

    expect(events(message)).to eq(%w[sent_to_platform])
  end

  it 'records edits and deletions once' do
    message = outgoing(source_id: 'wamid.FAKE5')

    message.update!(content_attributes: message.content_attributes.merge('is_edited' => true, 'previous_content' => 'antes'))
    message.update!(content: 'de novo', content_attributes: message.content_attributes.merge('is_edited' => true))
    message.update!(content_attributes: { deleted: true })

    expect(events(message)).to eq(%w[sent_to_platform edited deleted])
  end

  it 'records edits of incoming messages but not their delivery' do
    message = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                               source_id: 'wamid.CLIENTE')

    message.update!(status: :read)
    message.update!(content_attributes: { is_edited: true })

    expect(events(message)).to eq(%w[edited])
  end

  it 'does not track private notes or activity messages' do
    note = outgoing(private: true, source_id: nil)
    note.update!(status: :failed)
    activity = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :activity)
    activity.update!(content_attributes: { deleted: true })

    expect(MessageStatusEvent.where(message_id: [note.id, activity.id])).to be_empty
  end

  it 'never stops the message from being saved when recording fails' do
    message = outgoing(source_id: nil)
    allow(MessageStatusEvent).to receive(:insert_all).and_raise(ActiveRecord::StatementInvalid, 'falha fictícia')
    allow(Rails.logger).to receive(:error)

    expect { message.update!(status: :delivered) }.not_to raise_error
    expect(message.reload.status).to eq('delivered')
    expect(Rails.logger).to have_received(:error).with(/MessageStatusTracking/)
  end

  it 'goes away with the message' do
    message = outgoing(source_id: 'wamid.FAKE6')

    expect { message.destroy! }.to change(MessageStatusEvent, :count).by(-1)
  end
end
