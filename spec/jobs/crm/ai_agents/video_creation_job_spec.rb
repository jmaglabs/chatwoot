# frozen_string_literal: true

require 'rails_helper'

# OpenRouter is faked with WebMock: a fictional key and job, no paid call.
RSpec.describe Crm::AiAgents::VideoCreationJob do
  include_context 'with CRM AI account key encryption'
  include ActiveJob::TestHelper

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:channel) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:conversation) { create(:conversation, account: account, inbox: channel.inbox) }
  let(:agent) do
    create(:crm_ai_agent, account: account, name: 'Luna', media_creation: 'images_and_videos', image_model: 'acme/pintor',
                          video_model: 'acme/filme').tap { |item| item.crm_ai_agent_inboxes.create!(inbox: channel.inbox) }
  end
  let(:mp4) { "\x00\x00\x00\x18ftypmp42#{'a' * 40}".b }
  let(:status_url) { 'https://openrouter.ai/api/v1/videos/job-123' }
  let!(:usage) do
    create(:crm_ai_usage, account: account, feature: 'video_creation', status: 'pending', provider: 'openrouter', model: 'acme/filme',
                          input_tokens: 0, output_tokens: 0, cost_cents: 160, latency_ms: nil, conversation_id: conversation.id,
                          source_type: 'CrmAiAgent', source_id: agent.id)
  end

  around do |example|
    WebMock.disable_net_connect!
    example.run
  ensure
    WebMock.disable_net_connect!(allow_localhost: true)
  end

  before do
    create(:crm_ai_setting, :active, account: account)
    create(:crm_ai_voice_key, account: account, provider: 'openrouter', api_key: 'fixture-openrouter-key')
    # The customer asked for the video a moment ago: the WhatsApp window is open.
    create(:message, account: account, inbox: channel.inbox, conversation: conversation, message_type: :incoming,
                     sender: conversation.contact, content: 'Me manda um vídeo?')
  end

  def stub_status(status, cost: nil)
    stub_request(:get, status_url).with(headers: { 'Authorization' => 'Bearer fixture-openrouter-key' })
                                  .to_return(status: 200, body: { id: 'job-123', status: status, usage: { cost: cost }.compact }.to_json)
  end

  def run_job(poll = 1)
    perform_enqueued_jobs(only: Crm::OutboundDeliveryJob) { described_class.perform_now(usage.id, 'job-123', 77, poll) }
  end

  def public_replies
    conversation.messages.outgoing.where(private: false)
  end

  def notes
    conversation.messages.where(private: true).pluck(:content)
  end

  it 'sends the ready video as an answer of the agent and records its real cost' do
    stub_status('completed', cost: 1.2)
    content = stub_request(:get, "#{status_url}/content?index=0").to_return(status: 200, body: mp4, headers: { 'Content-Type' => 'video/mp4' })

    run_job

    expect(content).to have_been_requested.once
    expect(usage.reload).to have_attributes(status: 'ok', error_code: nil)
    expect(usage.cost_cents).to eq(120)
    reply = public_replies.sole
    expect(reply.sender).to eq(agent.agent_bot)
    expect(reply.attachments.sole).to have_attributes(file_type: 'video')
    expect(reply.attachments.sole.file.blob.content_type).to eq('video/mp4')
  end

  it 'asks again later while the video is being made' do
    stub_status('in_progress')

    expect { run_job(3) }.to have_enqueued_job(described_class).with(usage.id, 'job-123', 77, 4)
    expect(usage.reload.status).to eq('pending')
  end

  it 'gives up after the last round, keeping the estimate in the budget, and tells the team' do
    stub_status('pending')

    expect { run_job(Crm::Ai::MediaCreation::VIDEO_POLLS) }.not_to have_enqueued_job(described_class)
    expect(usage.reload).to have_attributes(status: 'error', error_code: 'media_timeout')
    expect(usage.cost_cents).to eq(160)
    expect(notes).to eq([I18n.t('crm_ai_agents.media_creation.video_failed', locale: :pt_BR)])
  end

  it 'records a failed video without cost and tells the team' do
    stub_status('failed')

    run_job

    expect(usage.reload).to have_attributes(status: 'error', error_code: 'media_video_failed', cost_cents: 0)
    expect(notes.size).to eq(1)
    expect(public_replies).to be_empty
  end

  it 'does not send the video when a person took the conversation' do
    stub_status('completed', cost: 1.2)
    stub_request(:get, "#{status_url}/content?index=0").to_return(status: 200, body: mp4)
    conversation.update!(assignee: create(:user, account: account))

    run_job

    expect(usage.reload.status).to eq('ok')
    expect(public_replies).to be_empty
    expect(notes).to eq([I18n.t('crm_ai_agents.media_creation.video_not_sent', locale: :pt_BR)])
  end

  it 'stops when the OpenRouter key was turned off, and does nothing for a row that is not pending' do
    CrmAiVoiceKey.find_by(account_id: account.id).update!(enabled: false)

    run_job
    expect(usage.reload).to have_attributes(status: 'error', error_code: 'media_key_removed', cost_cents: 160)

    run_job
    expect(a_request(:get, /openrouter\.ai/)).not_to have_been_made
  end
end
