require 'rails_helper'

RSpec.describe TwilioVoice::Ai::Settings do
  include_context 'with Twilio voice encryption'

  it 'starts off, with the defaults' do
    settings = described_class.new({})

    expect(settings).not_to be_enabled
    expect(settings.to_h).to eq(described_class::DEFAULTS)
  end

  it 'falls back to the default for values outside the lists and ranges' do
    settings = described_class.new('enabled' => 'true', 'model' => 'gpt-unknown', 'voice' => 'robot', 'max_seconds' => '5000',
                                   'max_cost_cents' => 'x', 'greeting' => "  Olá,\n tudo bem?  ", 'agent_id' => '7', 'other' => 1)

    expect(settings.to_h).to eq('enabled' => true, 'agent_id' => 7, 'model' => 'gpt-realtime-2.1-mini', 'voice' => 'marin',
                                'greeting' => 'Olá, tudo bem?', 'max_seconds' => 300, 'max_cost_cents' => 50,
                                'take_message' => true)
  end

  it 'takes a message after an unanswered transfer unless the inbox turns it off' do
    expect(described_class.new({})).to be_take_message
    expect(described_class.new('take_message' => 'false')).not_to be_take_message
    expect(described_class.new('take_message' => '')).not_to be_take_message
  end

  describe 'on the inbox' do
    let(:channel) { create(:channel_twilio_voice) }

    it 'keeps the other values on a partial save' do
      channel.update!(ai_voice_settings: { voice: 'cedar', max_seconds: 120 })
      channel.update!(ai_voice_settings: { enabled: true })

      expect(channel.reload.ai_voice_settings).to include('enabled' => true, 'voice' => 'cedar', 'max_seconds' => 120)
    end

    it 'refuses an AI agent of another account' do
      other_agent = create(:crm_ai_agent)
      channel.ai_voice_settings = { agent_id: other_agent.id }

      expect(channel).not_to be_valid
      expect(channel.errors[:ai_voice_settings]).to be_present
    end

    it 'gives Twilio the WebSocket address of the inbox' do
      expect(channel.media_stream_url).to eq("ws://localhost:3000/twilio/voice/#{channel.webhook_token}/media_stream")
    end
  end
end
