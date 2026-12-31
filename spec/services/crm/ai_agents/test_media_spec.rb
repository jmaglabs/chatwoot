# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Crm::AiAgents::TestMedia, :knowledge_files do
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

  def pdf(bytes, type = 'application/pdf')
    Rack::Test::UploadedFile.new(StringIO.new(bytes), type, true, original_filename: 'pedido.pdf')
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

  describe 'a PDF' do
    let(:config) { { 'read_pdfs' => true } }
    let(:orders) { pdf_bytes('Pedido 1234 de Ana, total de R$ 150,00, entrega na sexta-feira.') }

    it 'keeps its text for the answers of the test, outside the account' do
      sent = send_file(pdf(orders, 'application/octet-stream'))

      expect(sent).to include(kind: 'pdf', pdf: be_present, photo: nil, error: nil, cost_cents: 0.0)
      expect(ActiveStorage::Blob.count).to eq(0)

      answer({ role: 'user', content: 'Confere?', pdf: sent[:pdf] })
      expect(client).to have_received(:chat) do |messages:, **|
        expect(messages.sole[:content]).to include('"pedido.pdf"', 'Pedido 1234 de Ana', 'Confere?')
        expect(messages.sole[:images]).to be_blank
      end
    end

    it 'keeps the pages of a scan as pictures' do
      token = send_file(pdf(pdf_bytes(*([:image] * 7))))[:pdf]

      answer({ role: 'user', content: '', pdf: token })
      expect(client).to have_received(:chat) { |messages:, **| expect(messages.sole[:images].size).to eq(5) }
    end

    it 'does not find one that expired, and shows what cannot be read' do
      expect { answer({ role: 'user', content: '', pdf: 'expired' }) }.to raise_error(described_class::PdfGone)
      expect(send_file(pdf('broken'))).to include(error: 'pdf_unreadable', pdf: nil, handoff: hash_including(reason: 'pdf_unread'))
    end

    it 'calls a person when the model sees no pictures or the agent in charge reads no PDFs' do
      target = create(:crm_ai_agent, account: account, name: 'Vendas')
      token = send_file(pdf(pdf_bytes(:image)))[:pdf]

      result = answer({ role: 'user', content: '', pdf: token }, answering_id: target.id, config: config.merge('route_agent_ids' => [target.id]))
      expect(result).to include(agent_name: 'Vendas', error: 'pdf_not_accepted', handoff: hash_including(reason: 'pdf_unread'))

      agent.update_columns(model: 'gpt-3.5-turbo') # rubocop:disable Rails/SkipsModelValidations
      expect(send_file(pdf(pdf_bytes(:image)))).to include(error: 'pdf_scan')
      expect(client).not_to have_received(:chat)
    end
  end

  describe 'a video', :video_files do
    let(:config) { { 'see_videos' => true, 'hear_audio' => true } }

    before do
      allow(transcriber).to receive(:call).and_return(Crm::Ai::Result.success(content: 'Está vazando aqui.', usage: usage))
    end

    def video(bytes = video_bytes, type = 'video/mp4')
      upload(bytes, type)
    end

    it 'keeps its frames and what is said in it for the answers of the test, outside the account' do
      sent = send_file(video)

      expect(sent).to include(kind: 'video', video: be_present, text: 'Está vazando aqui.', cost_cents: 0.02, error: nil, handoff: nil)
      expect(ActiveStorage::Blob.count).to eq(0)

      answer({ role: 'user', content: 'Conserta?', video: sent[:video] })
      expect(client).to have_received(:chat) do |messages:, **|
        expect(messages.sole[:content]).to include('[Video from the customer, 6 s long', 'Está vazando aqui.', 'Conserta?')
        expect(messages.sole[:images].size).to eq(3)
      end
    end

    it 'hears a file with only sound as an audio, although browsers call it a video' do
      expect(send_file(video(video_bytes(:sound_only)))).to include(kind: 'audio', text: 'Está vazando aqui.', video: nil)
      expect(send_file(video(file_fixture('audio/tone.ogg').binread, 'video/ogg'))).to include(kind: 'audio', video: nil)
    end

    it 'says that a broken mp4 is a video it cannot read, also with "Ouve áudios" off' do
      expect(send_file(video('broken'), config: { 'see_videos' => true }))
        .to include(kind: 'video', error: 'video_format', video: nil, handoff: hash_including(reason: 'video_unread'))
    end

    it 'does not find one that expired, and shows what cannot be read' do
      expect { answer({ role: 'user', content: '', video: 'expired' }) }.to raise_error(described_class::VideoGone)
      expect(send_file(video('broken', 'video/quicktime')))
        .to include(error: 'video_format', video: nil, handoff: hash_including(reason: 'video_unread'))
    end

    it 'calls a person when the agent in charge does not see videos' do
      target = create(:crm_ai_agent, account: account, name: 'Vendas')
      token = send_file(video)[:video]

      result = answer({ role: 'user', content: '', video: token }, answering_id: target.id, config: config.merge('route_agent_ids' => [target.id]))

      expect(result).to include(agent_name: 'Vendas', error: 'video_not_accepted', handoff: hash_including(reason: 'video_unread'))
      expect(client).not_to have_received(:chat)
    end

    it 'is refused while the option is off' do
      expect { send_file(video(video_bytes, 'video/quicktime'), config: { 'hear_audio' => true }) }
        .to raise_error(described_class::Refused, 'test_media_off')
    end
  end

  it 'follows the options of the form and refuses other files' do
    expect { send_file(audio, config: {}) }.to raise_error(described_class::Refused, 'test_media_off')
    expect { send_file(photo, config: { 'hear_audio' => true }) }.to raise_error(described_class::Refused, 'test_media_off')
    expect { send_file(pdf(pdf_bytes('Oi'))) }.to raise_error(described_class::Refused, 'test_media_off')
    expect { send_file(upload('PK', 'application/zip')) }.to raise_error(described_class::Refused, 'test_media_unknown')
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
