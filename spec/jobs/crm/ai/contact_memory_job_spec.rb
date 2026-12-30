require 'rails_helper'

RSpec.describe Crm::Ai::ContactMemoryJob do
  let(:conversation) { create(:conversation) }
  let(:reading) { instance_double(Crm::Ai::ContactMemoryReading, perform: nil) }

  before { allow(Crm::Ai::ContactMemoryReading).to receive(:new).and_return(reading) }

  it 'reads the conversation once', :aggregate_failures do
    expect { described_class.perform_now(conversation.id, 7) }.not_to have_enqueued_job(described_class)
    expect(Crm::Ai::ContactMemoryReading).to have_received(:new).with(conversation, message_id: 7)
  end

  it 'comes back when the reading must wait, a few times only', :aggregate_failures do
    allow(reading).to receive(:perform).and_return(15.seconds)

    expect { described_class.perform_now(conversation.id, 7) }.to have_enqueued_job(described_class).with(conversation.id, 7, 2)
    expect { described_class.perform_now(conversation.id, 7, described_class::MAX_TRIES) }.not_to have_enqueued_job(described_class)
  end

  it 'does not repeat a reading that broke, which may have been paid' do
    allow(reading).to receive(:perform).and_raise(StandardError, 'x')

    expect { described_class.perform_now(conversation.id, 7) }.not_to have_enqueued_job(described_class)
  end

  it 'does nothing for a conversation that is gone' do
    described_class.perform_now(0, 7)
    expect(Crm::Ai::ContactMemoryReading).not_to have_received(:new)
  end
end
