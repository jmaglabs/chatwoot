require 'rails_helper'

# Respostas em áudio inside the turn of the AI (Crm::AiAgents::Responder). The
# model and the voice service are stubbed: no paid call, no real key.
RSpec.describe Crm::AiAgents::VoiceReply do
  include ActiveJob::TestHelper

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:channel) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:inbox) { channel.inbox }
  let!(:agent) do
    create(:crm_ai_agent, account: account, name: 'Luna', voice_reply: 'always', voice_provider: 'elevenlabs', voice_id: 'voz123').tap do |item|
      item.crm_ai_agent_inboxes.create!(inbox: inbox)
    end
  end
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:speaker) { instance_double(Crm::Ai::Voice::Speaker) }
  let(:ogg) { "OggS\x00\x02#{'a' * 40}".b }
  let(:usage) { create(:crm_ai_usage, account: account, provider: 'elevenlabs', model: 'eleven_multilingual_v2') }
  let(:run) { CrmAiRun.order(:id).last }
  let(:voice_step) { run.steps.find { |step| step['type'] == 'voice' } }

  before do
    allow(Crm::Ai::Client).to receive(:new).and_return(client)
    allow(Crm::Ai::Voice::Speaker).to receive(:new).and_return(speaker)
    allow(speaker).to receive(:call).and_return(Crm::Ai::Voice::Speech.new(status: :ok, usage: usage, audio: ogg, content_type: 'audio/ogg'))
  end

  def answers(content, tool_calls: [])
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: content, tool_calls: tool_calls, usage: nil))
  end

  def customer_says(text, audio: false)
    message = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                               sender: conversation.contact, content: text)
    if audio
      message.attachments.new(account_id: account.id, file_type: :audio).tap do |attachment|
        attachment.file.attach(io: StringIO.new(ogg), filename: 'audio.ogg', content_type: 'audio/ogg')
        attachment.save!
      end
    end
    perform_enqueued_jobs(only: Crm::OutboundDeliveryJob) { Crm::AiAgents::Responder.new(message).perform }
  end

  def replies
    conversation.messages.outgoing.where(private: false).order(:id)
  end

  it 'answers with a voice message that keeps the text for the team' do
    answers('Abrimos às **9h**. 😊')

    customer_says('Que horas abrem?')

    reply = replies.sole
    expect(reply).to have_attributes(content: 'Abrimos às **9h**. 😊', sender: agent.agent_bot)
    expect(reply.attachments.sole).to have_attributes(file_type: 'audio', meta: { 'is_voice_message' => true })
    expect(reply.push_event_data[:attachments].sole).to include(spoken_content: true, transcribed_text: '')
    expect(reply.attachments.sole.file.blob.slice(:content_type, :filename).transform_values(&:to_s))
      .to eq('content_type' => 'audio/ogg', 'filename' => 'resposta.ogg')
    expect(speaker).to have_received(:call).with('Abrimos às 9h.')
    expect(Crm::Ai::Voice::Speaker).to have_received(:new).with(account: account, agent: agent, conversation: conversation)
    expect([voice_step.slice('type', 'agent', 'provider', 'model', 'reason'), run.outcome])
      .to eq([{ 'type' => 'voice', 'agent' => 'Luna', 'provider' => 'elevenlabs', 'model' => 'eleven_multilingual_v2' }, 'replied'])
  end

  it 'sends the links after the audio, in text' do
    answers('Veja o catálogo em https://loja.example.com/catalogo. Qualquer dúvida, chame!')

    customer_says('Tem catálogo?')

    expect(replies.map { |reply| [reply.content, reply.attachments.size] }).to eq(
      [['Veja o catálogo em. Qualquer dúvida, chame!', 1], ['https://loja.example.com/catalogo', 0]]
    )
  end

  it 'sends an answer of many paragraphs as one audio' do
    answers("Temos dois planos.\n\nO básico e o completo.")

    customer_says('Quais planos?')

    expect(replies.sole).to have_attributes(content: "Temos dois planos.\n\nO básico e o completo.")
    expect(replies.sole.attachments.size).to eq(1)
  end

  context 'when the agent answers in audio only to audio' do
    before { agent.update!(voice_reply: 'when_audio') }

    it 'answers a text in text' do
      answers('Claro!')

      customer_says('Oi')

      expect(replies.sole.attachments).to be_empty
      expect(speaker).not_to have_received(:call)
      expect(voice_step).to be_nil
    end

    it 'answers an audio in audio' do
      answers('Claro!')

      customer_says('Oi', audio: true)

      expect(replies.sole.attachments.sole.file_type).to eq('audio')
    end
  end

  it 'answers in text on a channel without audio and says why' do
    other = create(:channel_api, account: account).inbox
    agent.crm_ai_agent_inboxes.create!(inbox: other)
    conversation.update!(inbox: other)
    answers('Claro!')

    customer_says('Oi')

    expect(replies.sole).to have_attributes(content: 'Claro!')
    expect(replies.sole.attachments).to be_empty
    expect(speaker).not_to have_received(:call)
    expect(voice_step).to include('reason' => 'channel_no_audio')
  end

  it 'answers in text when the agent has no voice of ElevenLabs yet' do
    agent.update!(voice_id: nil)
    answers('Claro!')

    customer_says('Oi')

    expect(replies.sole.attachments).to be_empty
    expect(voice_step).to include('reason' => 'no_voice')
  end

  it 'answers a long text in text' do
    answers('a' * 1_501)

    customer_says('Oi')

    expect(replies.sole.attachments).to be_empty
    expect(voice_step).to include('reason' => 'too_long')
  end

  it 'answers in text when the voice service fails, with the reason in Execuções' do
    allow(speaker).to receive(:call).and_return(Crm::Ai::Result.failure('voice_invalid_key', usage: usage))
    answers('Claro!')

    customer_says('Oi')

    expect(replies.sole).to have_attributes(content: 'Claro!')
    expect(replies.sole.attachments).to be_empty
    expect(voice_step).to include('reason' => 'voice_invalid_key')
  end

  it 'never reads a handoff aloud' do
    call = { id: 'c1', name: Crm::AiAgents::HandoffTool.tool_name, arguments: { 'reason' => 'pedido' } }
    answers('Vou chamar alguém.', tool_calls: [call])

    customer_says('Quero falar com alguém')

    expect(speaker).not_to have_received(:call)
  end

  it 'leaves an agent with audio off in text' do
    agent.update!(voice_reply: 'off')
    answers('Claro!')

    customer_says('Oi')

    expect(replies.sole.attachments).to be_empty
    expect(Crm::Ai::Voice::Speaker).not_to have_received(:new)
  end
end
