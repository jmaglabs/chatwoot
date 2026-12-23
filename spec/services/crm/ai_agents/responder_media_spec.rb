# frozen_string_literal: true

require 'rails_helper'

# Imagens e vídeos inside the turn of the AI (Crm::AiAgents::Responder). The model
# and the image creator are stubbed: no call to OpenRouter, no real key, nothing paid.
RSpec.describe Crm::AiAgents::Responder do
  include_context 'with CRM AI account key encryption'
  include ActiveJob::TestHelper

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:channel) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:inbox) { channel.inbox }
  let!(:agent) do
    create(:crm_ai_agent, account: account, name: 'Luna', media_creation: 'images', image_model: 'acme/pintor').tap do |item|
      item.crm_ai_agent_inboxes.create!(inbox: inbox)
    end
  end
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:creator) { instance_double(Crm::Ai::MediaCreation::Creator) }
  let(:png) { "\x89PNG\r\n\x1A\n#{'a' * 40}".b }
  let(:blob) { ActiveStorage::Blob.create_and_upload!(io: StringIO.new(png), filename: 'imagem.png', content_type: 'image/png') }
  let(:usage) { create(:crm_ai_usage, account: account, feature: 'image_creation', provider: 'openrouter', model: 'acme/pintor') }
  let(:run) { CrmAiRun.order(:id).last }

  before do
    create(:crm_ai_voice_key, account: account, provider: 'openrouter', api_key: 'fixture-openrouter-key')
    allow(Crm::Ai::Client).to receive(:new).and_return(client)
    allow(Crm::Ai::MediaCreation::Creator).to receive(:new).and_return(creator)
    allow(creator).to receive(:image).and_return(Crm::Ai::MediaCreation::Creator::Outcome.new(code: nil, blob: blob, job_id: nil, usage: usage))
  end

  # The model calls create_image while it writes, then answers.
  def answers_with_image(content, tool_calls: [])
    allow(client).to receive(:chat) do |**request|
      request[:tools].find { |tool| tool.name == 'create_image' }.execute(description: 'uma bicicleta vermelha', shape: 'square')
      Crm::Ai::Result.success(content: content, tool_calls: tool_calls, usage: nil)
    end
  end

  def customer_says(text)
    message = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                               sender: conversation.contact, content: text)
    perform_enqueued_jobs(only: Crm::OutboundDeliveryJob) { described_class.new(message).perform }
  end

  def replies
    conversation.messages.outgoing.where(private: false).order(:id)
  end

  it 'sends the image it created before the text of the answer' do
    answers_with_image('Aqui está a ilustração da bicicleta, feita por IA.')

    customer_says('Me manda uma imagem de bicicleta?')

    expect(replies.map { |reply| [reply.content.to_s, reply.attachments.map(&:file_type)] })
      .to eq([['', ['image']], ['Aqui está a ilustração da bicicleta, feita por IA.', []]])
    expect(replies.first.sender).to eq(agent.agent_bot)
    expect(creator).to have_received(:image).with('uma bicicleta vermelha', shape: 'square')
    expect(run.steps.find { |step| step['type'] == 'tool' }).to include('tool' => 'create_image', 'media' => true, 'status' => 'ok',
                                                                        'model' => 'acme/pintor')
  end

  it 'throws the image away when the answer passes the conversation to a person' do
    call = { id: 'c1', name: Crm::AiAgents::HandoffTool.tool_name, arguments: { 'reason' => 'pedido' } }
    answers_with_image('Vou chamar alguém.', tool_calls: [call])

    expect { customer_says('Quero falar com alguém') }.to have_enqueued_job(ActiveStorage::PurgeJob)
    expect(replies.flat_map(&:attachments)).to be_empty
  end
end
