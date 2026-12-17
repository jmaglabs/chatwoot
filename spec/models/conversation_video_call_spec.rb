require 'rails_helper'

RSpec.describe ConversationVideoCall do
  describe '.ice_servers' do
    it 'uses free STUN by default' do
      expect(described_class.ice_servers).to eq(described_class::DEFAULT_ICE_SERVERS)
    end

    it 'reads VIDEO_CALL_ICE_SERVERS and ignores invalid JSON' do
      turn = [{ 'urls' => 'turn:turn.example.com:3478', 'username' => 'u', 'credential' => 'p' }]
      with_modified_env(VIDEO_CALL_ICE_SERVERS: turn.to_json) { expect(described_class.ice_servers).to eq(turn) }
      with_modified_env(VIDEO_CALL_ICE_SERVERS: '{broken') do
        expect(described_class.ice_servers).to eq(described_class::DEFAULT_ICE_SERVERS)
      end
    end
  end

  describe '.link_ttl' do
    it 'defaults to 30 minutes and stays between 3 and 240' do
      expect(described_class.link_ttl).to eq(30.minutes)
      with_modified_env(VIDEO_CALL_LINK_TTL_MINUTES: '1') { expect(described_class.link_ttl).to eq(3.minutes) }
      with_modified_env(VIDEO_CALL_LINK_TTL_MINUTES: '999') { expect(described_class.link_ttl).to eq(240.minutes) }
    end
  end

  it 'creates a random 64-hex token per room' do
    first = create(:conversation_video_call)
    second = create(:conversation_video_call)

    expect(first.token).to match(described_class::TOKEN_FORMAT)
    expect(first.token).not_to eq(second.token)
  end
end
