# frozen_string_literal: true

require 'rails_helper'

# An agent that sees videos, from the message to the answer.
RSpec.describe Crm::AiAgents::MediaVideos, :knowledge_files, :video_files do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:options) { { see_videos: true } }
  let!(:agent) do
    create(:crm_ai_agent, account: account, handoff_message: 'Vou chamar alguém.', **options).tap do |item|
      item.crm_ai_agent_inboxes.create!(inbox: inbox)
    end
  end
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:transcriber) { instance_double(Crm::Ai::Transcriber) }
  let(:requests) { [] }
  let(:run) { CrmAiRun.order(:id).last }
  let(:handoff) { CrmAiHandoff.find_by(conversation: conversation) }

  before do
    allow(Crm::Ai::Client).to receive(:new).and_return(client)
    allow(Crm::Ai::Transcriber).to receive(:new).and_return(transcriber)
    allow(client).to receive(:chat) do |**request|
      requests << request
      success('Certo!')
    end
    allow(transcriber).to receive(:call).and_return(success('Está vazando aqui.'))
  end

  def success(content)
    Crm::Ai::Result.success(content: content, usage: nil)
  end

  def customer_sends(*files, text: nil)
    message = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                               sender: conversation.contact, content: text)
    files.each do |bytes|
      attachment = message.attachments.new(account_id: account.id, file_type: :video)
      attachment.file.attach(io: StringIO.new(bytes), filename: 'video.mp4', content_type: 'video/mp4')
      attachment.save!
    end
    message
  end

  def answered
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, sender: agent.agent_bot, content: 'Certo!')
  end

  def respond(message)
    Crm::AiAgents::Responder.new(message).perform
  end

  def read
    requests.last[:messages]
  end

  def pictures
    read.map { |item| Array(item[:images]).size }
  end

  it 'answers a message with only a video, from its frames and what is said in it' do
    message = customer_sends(video_bytes(seconds: 12))

    respond(message)

    expect(read.last).to include(
      content: '[Video from the customer, 12 s long. You see only still frames of it (6), in order, attached as pictures: ' \
               'what happens between them you did not see. What is said in it, transcribed]: Está vazando aqui.',
      said: 'Está vazando aqui.'
    )
    expect(read.last[:images]).to all(be_a(Crm::Ai::Photo))
    expect(pictures).to eq([6])
    expect(requests.last[:system]).to include('never say that you cannot watch videos')
  end

  it 'keeps what was said with the message, for the people of the inbox' do
    message = customer_sends(video_bytes)

    respond(message)

    expect(message.attachments.first.reload.meta).to include('transcribed_text' => 'Está vazando aqui.')
    expect(message.attachments.first.push_event_data).to include(transcribed_text: 'Está vazando aqui.')
    expect(run.steps.pluck('type')).to include('audio')
    expect(handoff).to be_nil
  end

  it 'transcribes each video once, and shows the newest of the older ones again' do
    2.times { customer_sends(video_bytes) }
    respond(customer_sends(text: 'Olha só'))
    answered
    respond(customer_sends(text: 'Conserta?'))

    expect(transcriber).to have_received(:call).twice
    expect(pictures).to eq([0, 3, 0, 0, 0])
    expect(read.first[:content]).to start_with('[The customer sent a video that you cannot see.').and include('Está vazando aqui.')
  end

  it 'says so when the video has no sound, without asking for a transcription' do
    respond(customer_sends(video_bytes(sound: false)))

    expect(read.last[:content]).to end_with('It has no sound.]')
    expect(transcriber).not_to have_received(:call)
  end

  it 'says so when nobody speaks in it' do
    allow(transcriber).to receive(:call).and_return(success(''))

    respond(customer_sends(video_bytes))

    expect(read.last[:content]).to end_with('Nobody speaks in it.]')
  end

  it 'still shows the frames to a provider that hears no audio, and says the sound was not heard' do
    allow(transcriber).to receive(:call).and_raise(Crm::Ai::MediaError, 'audio_not_accepted')

    respond(customer_sends(video_bytes))

    expect(read.last[:content]).to end_with('You could not hear its sound: never suppose what is said in it.]')
    expect(pictures).to eq([3])
    expect(handoff).to be_nil
  end

  it 'calls a person when the sound could not be transcribed' do
    allow(transcriber).to receive(:call).and_return(Crm::Ai::Result.blocked(:over_budget, usage: nil))

    respond(customer_sends(video_bytes))

    expect(requests).to be_empty
    expect(handoff).to have_attributes(reason: 'ai_unavailable', summary: 'over_budget')
  end

  it 'calls a person when the video cannot be read, without asking the model' do
    respond(customer_sends('not a video'))

    expect(requests).to be_empty
    expect(handoff).to have_attributes(reason: 'video_unread', summary: I18n.t('crm_ai_agents.handoff.media.video_format', locale: :pt_BR))
    expect(CrmOutboundMessage.where(conversation: conversation).pluck(:content)).to eq(['Vou chamar alguém.'])
    expect(run).to have_attributes(outcome: 'handoff', problem: 'video_format')
  end

  it 'calls a person when the model of the agent sees no pictures' do
    agent.update_columns(model: 'gpt-3.5-turbo') # rubocop:disable Rails/SkipsModelValidations

    respond(customer_sends(video_bytes, text: 'Olha só'))

    expect(run.problem).to eq('video_not_accepted')
    expect(transcriber).not_to have_received(:call)
  end

  context 'with the option off' do
    let(:options) { { see_images: true, hear_audio: true } }

    it 'does not answer a message with only a video, nor opens it' do
      respond(customer_sends(video_bytes))

      expect(requests).to be_empty
      expect(handoff).to be_nil
      expect(transcriber).not_to have_received(:call)
    end

    it 'tells the model there is a video it cannot see' do
      respond(customer_sends(video_bytes, text: 'Olha só'))

      expect(read.last[:content]).to eq("#{Crm::AiAgents::MediaText::VIDEO_NOT_SEEN}\nOlha só")
      expect(pictures).to eq([0])
      expect(transcriber).not_to have_received(:call)
    end
  end
end
