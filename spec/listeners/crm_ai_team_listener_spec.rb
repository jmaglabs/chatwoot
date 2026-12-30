require 'rails_helper'

RSpec.describe CrmAiTeamListener do
  let(:listener) { described_class.instance }
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }
  let(:conversation) { create(:conversation, account: account) }

  def event_for(message)
    Events::Base.new('message.created', Time.zone.now, message: message)
  end

  it 'queues the answer for an @IA private note' do
    message = create(:message, conversation: conversation, account: account, inbox: conversation.inbox, message_type: :outgoing,
                               private: true, sender: user, content: '@IA resume')

    expect { listener.message_created(event_for(message)) }.to have_enqueued_job(Crm::AiTeam::ConversationNoteJob).with(message.id)
  end

  it 'ignores other messages' do
    message = create(:message, conversation: conversation, account: account, inbox: conversation.inbox, message_type: :outgoing,
                               private: false, sender: user, content: '@IA resume')

    expect { listener.message_created(event_for(message)) }.not_to have_enqueued_job(Crm::AiTeam::ConversationNoteJob)
  end

  it 'tells every message to the memory of the contact' do
    message = create(:message, conversation: conversation, account: account, inbox: conversation.inbox, content: 'Oi')
    allow(Crm::Ai::ContactMemoryReading).to receive(:message_created!)

    listener.message_created(event_for(message))
    expect(Crm::Ai::ContactMemoryReading).to have_received(:message_created!).with(message)
  end

  it 'checks what is left to do in a resolved conversation' do
    at = Time.zone.now
    allow(Crm::Ai::PendingAfterClose).to receive(:resolved!)
    listener.conversation_resolved(Events::Base.new('conversation.resolved', at, conversation: conversation))

    expect(Crm::Ai::PendingAfterClose).to have_received(:resolved!).with(conversation, at)
  end
end
