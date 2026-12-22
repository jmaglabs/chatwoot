require 'rails_helper'

RSpec.describe TwilioVoice::Ai::Settings do
  include_context 'with Twilio voice encryption'

  it 'starts with the defaults' do
    settings = described_class.new({})

    expect(settings.to_h).to eq(described_class::DEFAULTS)
  end

  it 'falls back to the default for values outside the lists and ranges' do
    settings = described_class.new('enabled' => 'true', 'model' => 'gpt-unknown', 'voice' => 'robot', 'max_seconds' => '5000',
                                   'max_cost_cents' => 'x', 'greeting' => "  Olá,\n tudo bem?  ", 'agent_id' => '7', 'other' => 1)

    expect(settings.to_h).to eq('model' => 'gpt-realtime-2.1-mini', 'voice' => 'marin',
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
      channel.update!(ai_voice_settings: { greeting: 'Olá!' })

      expect(channel.reload.ai_voice_settings).to include('greeting' => 'Olá!', 'voice' => 'cedar', 'max_seconds' => 120)
    end

    it 'drops the old switch and agent: who answers is chosen only in "Quem atende"' do
      channel.update!(ai_voice_settings: { enabled: true, agent_id: create(:crm_ai_agent).id, voice: 'cedar' })

      expect(channel.reload.ai_voice_settings.keys).not_to include('enabled', 'agent_id')
      expect(channel.ai_voice_settings['voice']).to eq('cedar')
      expect(channel).not_to be_ai_voice_on
    end

    it 'is on when "Quem atende" has an AI agent or a router, and off with an external bot' do
      inbox = channel.inbox
      CrmAiAgentInbox.create!(crm_ai_agent: create(:crm_ai_agent, account: channel.account), inbox: inbox)
      expect(channel.reload).to be_ai_voice_on

      CrmAiAgentInbox.where(inbox_id: inbox.id).delete_all
      expect(channel.reload).not_to be_ai_voice_on

      CrmAiRouterInbox.create!(crm_ai_router: create(:crm_ai_router, account: channel.account), inbox: inbox)
      expect(channel.reload).to be_ai_voice_on

      allow(channel.inbox).to receive(:external_bot_active?).and_return(true)
      expect(channel).not_to be_ai_voice_on
    end

    it 'gives Twilio the WebSocket address of the inbox' do
      expect(channel.media_stream_url).to eq("ws://localhost:3000/twilio/voice/#{channel.webhook_token}/media_stream")
    end
  end
end
