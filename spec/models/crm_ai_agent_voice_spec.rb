require 'rails_helper'

# Respostas em áudio of an agent (CrmAiAgentVoice).
RSpec.describe CrmAiAgent do
  let(:agent) { create(:crm_ai_agent) }

  it 'answers in text by default and checks the choices of Respostas em áudio' do
    expect(agent).to have_attributes(voice_reply: 'off', voice_replies?: false)

    agent.update!(voice_reply: 'when_audio', voice_provider: ' ElevenLabs ', voice_id: ' v1 ', voice_speed: 1)
    expect(agent.reload).to have_attributes(voice_reply: 'when_audio', voice_provider: 'elevenlabs', voice_id: 'v1', voice_speed: nil)

    agent.voice_speed = 0.9
    expect(agent).to be_valid
    expect(agent.voice_speed).to eq(0.9)

    %i[voice_reply voice_provider voice_id voice_speed].zip(['loud', 'google', '../x', 2]).each do |field, value|
      expect(agent.dup.tap { |copy| copy.assign_attributes(field => value) }).not_to be_valid
    end
  end

  it 'keeps the choices in a version, as the rest of the configuration' do
    config = Crm::AiAgents::Config.of(agent.tap { |item| item.update!(voice_reply: 'always', voice_provider: 'deepgram', voice_speed: 1.1) })

    expect(config).to include('voice_reply' => 'always', 'voice_provider' => 'deepgram', 'voice_id' => nil, 'voice_speed' => 1.1)
    expect(Crm::AiAgents::Config.changed_fields({}, config)).to include('voice_reply', 'voice_provider', 'voice_speed')
    expect(Crm::AiAgents::Config.changed_fields(config, config)).to be_empty
  end

  it 'turns the audio off when an old version or an outside call still has OpenAI' do
    agent.update!(voice_reply: 'always', voice_provider: 'OpenAI', voice_id: 'nova', voice_speed: 1.1)

    expect(agent.reload).to have_attributes(voice_reply: 'off', voice_provider: nil, voice_id: nil, voice_speed: nil)
  end
end
