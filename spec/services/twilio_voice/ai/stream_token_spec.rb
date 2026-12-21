require 'rails_helper'

RSpec.describe TwilioVoice::Ai::StreamToken do
  include_context 'with Twilio voice encryption'

  let(:call) { create(:twilio_voice_call, status: 'in_progress') }

  it 'gives back the call of a valid token with its CallSid' do
    token = described_class.issue(call)

    expect(described_class.call_id(token, call.provider_call_id)).to eq(call.id)
  end

  it 'refuses another CallSid, a changed token or an old token' do
    token = described_class.issue(call)

    expect(described_class.call_id(token, 'CA-other')).to be_nil
    expect(described_class.call_id("#{token}x", call.provider_call_id)).to be_nil
    expect(described_class.call_id(nil, call.provider_call_id)).to be_nil
    travel(described_class::TTL + 1.second) { expect(described_class.call_id(token, call.provider_call_id)).to be_nil }
  end
end
