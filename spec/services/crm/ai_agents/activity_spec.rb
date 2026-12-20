require 'rails_helper'

RSpec.describe Crm::AiAgents::Activity do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:agent) { create(:crm_ai_agent, account: account, name: 'Luna') }
  let(:activity) { described_class.new(conversation, agent) }

  it 'keeps the state for at most 60 s, so a dead job never leaves it on' do
    activity.reading!
    expect(described_class.current(conversation)).to include('state' => 'reading', 'agent_name' => 'Luna')

    travel(61.seconds) { expect(described_class.current(conversation)).to be_nil }
  end

  it 'keeps typing until the last bubble goes out, never more than 60 s, and done! does not clear it' do
    freeze_time do
      activity.typing_until!(5.minutes.from_now)
      activity.done!

      expect(described_class.current(conversation)).to include('state' => 'typing', 'expires_at' => 60.seconds.from_now.to_i)
    end
  end

  it 'sends nothing on done! when nothing was shown' do
    allow(ActionCable.server).to receive(:broadcast)

    activity.done!

    expect(ActionCable.server).not_to have_received(:broadcast)
  end

  it 'cuts long tool names and never breaks the turn when the cable fails' do
    allow(ActionCable.server).to receive(:broadcast).and_raise(StandardError)

    expect { activity.tool!('x' * 100) }.not_to raise_error
    expect(described_class.current(conversation)['tool'].length).to eq(60)
  end
end
