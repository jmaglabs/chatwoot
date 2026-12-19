# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Crm::AiAgents::TestMedia do
  let(:account) { create(:account) }
  let(:agent) { create(:crm_ai_agent, account: account, handoff_message: 'Vou chamar alguém.') }
  let(:config) { { 'hear_audio' => true, 'see_images' => true } }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:transcriber) { instance_double(Crm::Ai::Transcriber) }
  let(:usage) { create(:crm_ai_usage, account: account, feature: 'test', cost_cents: 0.02) }
  let(:photo) { upload(KnowledgeFileHelpers::PNG, 'image/png') }

  before do
    allow(Crm::Ai::Client).to receive(:new).and_return(client)
    allow(Crm::Ai::Transcriber).to receive(:new).and_return(transcriber)
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: 'Certo!', usage: usage))
  end

  def upload(bytes, type)
    Rack::Test::UploadedFile.new(StringIO.new(bytes), type, true, original_filename: 'arquivo')
  end

  def audio
    upload(file_fixture('audio/tone.ogg').binread, 'audio/ogg')
  end

  def send_file(file, config: self.config, **)
    described_class.new(agent: agent, file: file, config: config, **).perform
  end

  def answer(*messages, **)
    Crm::AiAgents::TestRun.new(agent: agent, messages: messages, config: config, **).perform
  end

  it 'turns an audio into text, at the cost of a test' do
    allow(transcriber).to receive(:call).and_return(Crm::Ai::Result.success(content: 'Quero um orçamento.', usage: usage))

    expect(send_file(audio)).to include(kind: 'audio', text: 'Quero um orçamento.', cost_cents: 0.02, agent_id: agent.id, error: nil, handoff: nil)
    expect(Crm::Ai::Transcriber).to have_received(:new).with(account: account, agent: an_object_having_attributes(id: agent.id), feature: 'test')

    answer({ role: 'user', content: 'Quero um orçamento.', kind: 'audio' })
    expect(client).to have_received(:chat)
      .with(hash_including(messages: [hash_including(content: '[Audio from the customer, transcribed]: Quero um orçamento.')]))
  end

  it 'keeps a photo for the answers of the test, outside the account' do
    sent = send_file(photo)

    expect(sent).to include(kind: 'photo', photo: be_present, cost_cents: 0.0)
    expect(ActiveStorage::Blob.count).to eq(0)

    answer({ role: 'user', content: 'Tem esse?', photo: sent[:photo] })
    expect(client).to have_received(:chat) do |messages:, **|
      expect(messages.sole).to include(content: "[Photo from the customer, attached.]\nTem esse?")
      expect(messages.sole[:images].sole).to be_a(Crm::Ai::Photo)
    end
  end

  it 'does not find the photo of another account nor one that expired' do
    token = send_file(photo)[:photo]

    expect { described_class.photo(create(:account), token) }.to raise_error(described_class::PhotoGone)
    Redis::Alfred.delete(described_class.photo_key(account, token))
    expect { answer({ role: 'user', content: '', photo: token }) }.to raise_error(described_class::PhotoGone)
  end

  it 'shows the handoff of what cannot be read' do
    broken = send_file(upload('broken', 'image/png'))
    summary = I18n.t('crm_ai_agents.handoff.media.photo_format')
    expect(broken).to include(error: 'photo_format', photo: nil,
                              handoff: { reason: 'photo_unread', summary: summary, message: 'Vou chamar alguém.' })

    agent.update_columns(provider: 'anthropic', model: 'claude-haiku-5-5') # rubocop:disable Rails/SkipsModelValidations
    allow(transcriber).to receive(:call).and_raise(Crm::Ai::MediaError, 'audio_not_accepted')
    expect(send_file(audio)).to include(error: 'audio_not_accepted', handoff: hash_including(reason: 'audio_unread'))

    allow(transcriber).to receive(:call).and_return(Crm::Ai::Result.blocked(:over_budget, usage: nil))
    expect(send_file(audio)).to include(error: 'over_budget', handoff: hash_including(reason: 'ai_unavailable'))
  end

  it 'follows the options of the form and refuses other files' do
    expect { send_file(audio, config: {}) }.to raise_error(described_class::Refused, 'test_media_off')
    expect { send_file(photo, config: { 'hear_audio' => true }) }.to raise_error(described_class::Refused, 'test_media_off')
    expect { send_file(upload('%PDF', 'application/pdf')) }.to raise_error(described_class::Refused, 'test_media_unknown')
    expect { send_file('texto') }.to raise_error(described_class::Refused, 'test_media_unknown')
  end

  it 'calls a person when the agent that received the conversation does not see the photo' do
    target = create(:crm_ai_agent, account: account, name: 'Vendas')
    token = send_file(photo)[:photo]

    result = answer({ role: 'user', content: '', photo: token }, answering_id: target.id, config: config.merge('route_agent_ids' => [target.id]))

    expect(result).to include(agent_name: 'Vendas', error: 'photo_not_accepted', handoff: hash_including(reason: 'photo_unread'))
    expect(client).not_to have_received(:chat)
  end
end
