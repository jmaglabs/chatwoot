# frozen_string_literal: true

require 'rails_helper'

# The creator is stubbed: no call to OpenRouter, no real key, nothing paid.
RSpec.describe Crm::AiAgents::MediaCreation do
  include_context 'with CRM AI account key encryption'
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:agent) do
    create(:crm_ai_agent, account: account, media_creation: 'images_and_videos', image_model: 'acme/pintor', video_model: 'acme/filme')
  end
  let(:toolbox) { Crm::AiTools::Toolbox.new(agent: agent, conversation: conversation, source_id: 77) }
  let(:creator) { instance_double(Crm::Ai::MediaCreation::Creator) }
  let(:blob) { ActiveStorage::Blob.create_and_upload!(io: StringIO.new('png'), filename: 'imagem.png', content_type: 'image/png') }
  let(:usage) { create(:crm_ai_usage, account: account, feature: 'image_creation', provider: 'openrouter', model: 'acme/pintor', latency_ms: 900) }

  before do
    create(:crm_ai_voice_key, account: account, provider: 'openrouter', api_key: 'fixture-openrouter-key')
    allow(Crm::Ai::MediaCreation::Creator).to receive(:new).and_return(creator)
  end

  def session(for_agent: agent, test: false)
    described_class.new(agent: for_agent, conversation: conversation, source_id: 77, toolbox: toolbox, test: test)
  end

  def ok_image
    Crm::Ai::MediaCreation::Creator::Outcome.new(code: nil, blob: blob, job_id: nil, usage: usage)
  end

  describe 'tools' do
    it 'gives the image and video tools only as the administrator chose, with the OpenRouter key turned on' do
      expect(session.tools.map(&:name)).to eq(%w[create_image create_video])
      expect(session.prompt_section).to include('## Images and videos', 'create_video', 'personal data', 'illustration made by AI')

      agent.update!(media_creation: 'images')
      expect(session.tools.map(&:name)).to eq(%w[create_image])
      expect(session.prompt_section).not_to include('create_video')

      agent.update!(media_creation: 'off')
      expect([session.tools, session.prompt_section]).to eq([[], nil])

      agent.update!(media_creation: 'images')
      CrmAiVoiceKey.find_by(account_id: account.id).update!(enabled: false)
      expect(session.tools).to be_empty
    end

    it 'is in the toolbox of the agent and its tools ask for a description' do
      tool = toolbox.tools.find { |item| item.name == 'create_image' }

      expect(tool.parameters_schema.to_json).to include('"required":["description"]')
      expect(toolbox.prompt_section).to include('## Images and videos')
    end
  end

  describe '#create_image' do
    it 'creates one image per answer and sends it before the text, as an answer of the agent' do
      allow(creator).to receive(:image).and_return(ok_image)
      allow(Crm::Outbound).to receive(:enqueue).and_return([])
      media = session

      expect(media.create_image(' uma   bicicleta ', 'square')).to include(status: 'ok')
      expect(media.create_image('outra', nil)).to include(error: 'too_many')
      media.deliver

      expect(creator).to have_received(:image).once.with('uma bicicleta', shape: 'square')
      expect(Crm::Outbound).to have_received(:enqueue)
        .with(hash_including(conversation: conversation, content: '', source_id: 77, sender: agent.agent_bot,
                             payload: { attachment: { blob_id: blob.id } }))
      expect(toolbox.results).to eq([{ tool: 'create_image', media: true, status: 'ok', model: 'acme/pintor', latency_ms: 900 },
                                     { tool: 'create_image', media: true, status: 'limit' }])
    end

    it 'throws the image away when the answer was not sent' do
      allow(creator).to receive(:image).and_return(ok_image)
      media = session
      media.create_image('uma bicicleta', nil)

      expect { media.discard }.to have_enqueued_job(ActiveStorage::PurgeJob)
    end

    it 'stops at the limit of images of the conversation' do
      create_list(:crm_ai_usage, Crm::Ai::MediaCreation::MAX_IMAGES_PER_CONVERSATION, account: account, conversation_id: conversation.id,
                                                                                      feature: 'image_creation', status: 'ok')
      allow(creator).to receive(:image)

      expect(session.create_image('uma bicicleta', nil)).to include(error: 'too_many')
      expect(creator).not_to have_received(:image)
    end

    it 'tells the model to go on with words when it fails' do
      allow(creator).to receive(:image).and_return(Crm::Ai::MediaCreation::Creator::Outcome.new(code: 'media_no_credits', blob: nil,
                                                                                                job_id: nil, usage: usage))

      expect(session.create_image('uma bicicleta', nil)).to include(error: 'image_failed')
      expect(toolbox.results.sole).to include(status: 'error', error_code: 'media_no_credits')
    end

    it 'creates nothing in the test of the agent' do
      allow(creator).to receive(:image)

      expect(session(test: true).create_image('uma bicicleta', nil)).to include(status: 'not_run_in_test')
      expect(creator).not_to have_received(:image)
      expect(toolbox.results.sole).to eq(tool: 'create_image', media: true, status: 'simulated')
    end
  end

  describe '#create_video' do
    it 'asks for the video and leaves a job that sends it when it is ready' do
      pending_usage = nil
      allow(creator).to receive(:submit_video) do
        pending_usage = create(:crm_ai_usage, account: account, feature: 'video_creation', status: 'pending', conversation_id: conversation.id)
        Crm::Ai::MediaCreation::Creator::Outcome.new(code: nil, blob: nil, job_id: 'job-123', usage: pending_usage)
      end

      expect(session.create_video('um pôr do sol', 'portrait')).to include(status: 'started')
      expect(Crm::AiAgents::VideoCreationJob).to have_been_enqueued.with(pending_usage.id, 'job-123', 77)
      expect(session.create_video('outro', nil)).to include(error: 'too_many')
      expect(creator).to have_received(:submit_video).once
    end

    it 'counts a video that may have been charged even when it failed' do
      create(:crm_ai_usage, account: account, feature: 'video_creation', status: 'error', error_code: 'media_timeout',
                            cost_cents: 150, conversation_id: conversation.id)
      allow(creator).to receive(:submit_video)

      expect(session.create_video('um pôr do sol', nil)).to include(error: 'too_many')
      expect(creator).not_to have_received(:submit_video)
    end

    it 'does not count a failure that cost nothing' do
      create(:crm_ai_usage, account: account, feature: 'video_creation', status: 'error', error_code: 'media_no_credits',
                            cost_cents: 0, conversation_id: conversation.id)
      allow(creator).to receive(:submit_video).and_return(
        Crm::Ai::MediaCreation::Creator::Outcome.new(code: 'media_no_credits', blob: nil, job_id: nil, usage: usage)
      )

      session.create_video('um pôr do sol', nil)
      expect(creator).to have_received(:submit_video).once
    end
  end
end
