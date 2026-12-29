# frozen_string_literal: true

require 'rails_helper'

# An agent that hears audios and sees photos, from the message to the answer.
RSpec.describe 'Audios and photos in the answer of an AI agent' do # rubocop:disable RSpec/DescribeClass
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:options) { { hear_audio: true, see_images: true } }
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
    allow(transcriber).to receive(:call).and_return(success('Quero um orçamento.'))
  end

  def success(content, **)
    Crm::Ai::Result.success(content: content, usage: nil, **)
  end

  def attach(message, type, bytes, filename)
    attachment = message.attachments.new(account_id: account.id, file_type: type)
    attachment.file.attach(io: StringIO.new(bytes), filename: filename)
    attachment.save!
    attachment
  end

  def customer_sends(*types, text: nil, audio: file_fixture('audio/tone.ogg').binread, photo: KnowledgeFileHelpers::PNG)
    message = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                               sender: conversation.contact, content: text)
    types.each { |type| type == :audio ? attach(message, type, audio, 'voz.ogg') : attach(message, type, photo, 'foto.png') }
    message
  end

  def answered(text = 'Certo!')
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, sender: agent.agent_bot, content: text)
  end

  def respond(message)
    Crm::AiAgents::Responder.new(message).perform
  end

  def read
    requests.last[:messages]
  end

  def steps
    run.steps.pluck('type')
  end

  describe 'an audio' do
    it 'is answered as text, which also stays with the message' do
      message = customer_sends(:audio)
      allow(Rails.configuration.dispatcher).to receive(:dispatch).and_call_original

      respond(message)

      expect(read.last).to include(role: 'user', content: '[Audio from the customer, transcribed]: Quero um orçamento.',
                                   said: 'Quero um orçamento.')
      expect(requests.last[:system]).to include('never say that you cannot hear audios')
      expect(message.attachments.first.reload.meta).to include('transcribed_text' => 'Quero um orçamento.')
      expect(Rails.configuration.dispatcher).to have_received(:dispatch).with('message.updated', any_args)
      expect(Crm::Ai::Transcriber).to have_received(:new).with(account: account, agent: agent, conversation: conversation)
      expect(steps).to include('audio')
      expect(CrmOutboundMessage.where(conversation: conversation).pluck(:source_id)).to eq([message.id])
    end

    it 'is transcribed once' do
      respond(customer_sends(:audio))
      answered
      respond(customer_sends(text: 'E o prazo?'))

      expect(transcriber).to have_received(:call).once
      expect(read.first[:content]).to include('Quero um orçamento.')
    end

    it 'looks in the knowledge base for what was said' do
      create(:crm_knowledge_item, account: account, title: 'Orçamento', content: 'Orçamento sai em 1 dia.')

      respond(customer_sends(:audio))

      expect(requests.last[:system]).to include('Orçamento sai em 1 dia.')
    end

    it 'says so when nobody speaks in it' do
      allow(transcriber).to receive(:call).and_return(success(''))

      respond(customer_sends(:audio))

      expect(read.last[:content]).to eq(Crm::AiAgents::MediaText::NO_SPEECH)
    end

    it 'leaves the answer to the newer message when one arrives meanwhile' do
      message = customer_sends(:audio)
      allow(transcriber).to receive(:call) do
        customer_sends(text: 'Esquece, achei.')
        success('Quero um orçamento.')
      end

      respond(message)

      expect(requests).to be_empty
      expect(message.attachments.first.reload.meta).to include('transcribed_text' => 'Quero um orçamento.')
      expect(handoff).to be_nil
    end
  end

  describe 'a photo' do
    it 'goes to the model with the text of the message' do
      respond(customer_sends(:image, text: 'Tem esse?'))

      expect(read.last).to include(content: "[Photo from the customer, attached.]\nTem esse?", said: 'Tem esse?')
      expect(read.last[:images].sole).to be_a(Crm::Ai::Photo)
      expect(requests.last[:system]).to include('never say that you cannot see photos')
    end

    it 'goes along after the answer too, but only the newest of the older ones' do
      3.times { customer_sends(:image) }
      answered
      respond(customer_sends(text: 'E a outra?'))

      expect(read.map { |item| Array(item[:images]).size }).to eq([0, 1, 1, 0, 0])
      expect(read.first[:content]).to eq(Crm::AiAgents::MediaText::PHOTO_NOT_SEEN)
    end

    it 'sends 5 at most' do
      6.times { customer_sends(:image) }
      respond(customer_sends(text: 'Quanto fica tudo?'))

      expect(read.sum { |item| Array(item[:images]).size }).to eq(5)
    end
  end

  describe 'what cannot be read' do
    it 'calls a person and tells the customer, without asking the model' do
      respond(customer_sends(:image, photo: 'not a photo'))

      expect(requests).to be_empty
      expect(handoff).to have_attributes(reason: 'photo_unread', status: 'open',
                                         summary: I18n.t('crm_ai_agents.handoff.media.photo_format', locale: :pt_BR))
      expect(CrmOutboundMessage.where(conversation: conversation).pluck(:content)).to eq(['Vou chamar alguém.'])
      expect(run).to have_attributes(outcome: 'handoff', problem: 'photo_format')
    end

    it 'says it in words, in the language of the account' do
      allow(transcriber).to receive(:call).and_raise(Crm::Ai::MediaError, 'audio_not_accepted')

      respond(customer_sends(:audio))

      expect(handoff).to have_attributes(reason: 'audio_unread')
      expect(conversation.messages.where(private: true).last.content)
        .to include(I18n.t('crm_ai_agents.handoff.reasons.audio_unread', locale: :pt_BR),
                    I18n.t('crm_ai_agents.handoff.media.audio_not_accepted', locale: :pt_BR))
    end

    it 'calls a person when the provider fails or the monthly limit was reached' do
      allow(transcriber).to receive(:call).and_return(Crm::Ai::Result.blocked(:over_budget, usage: nil))

      respond(customer_sends(:audio))

      expect(requests).to be_empty
      expect(handoff).to have_attributes(reason: 'ai_unavailable', summary: 'over_budget')
    end

    it 'does not call again for what people already saw' do
      message = customer_sends(:image, photo: 'not a photo')
      respond(message)
      travel(1.minute) { handoff.update!(status: 'released', released_at: Time.current) }

      travel(2.minutes) { respond(customer_sends(text: 'Oi?')) }

      expect(requests.size).to eq(1)
      expect(read.first[:content]).to eq(Crm::AiAgents::MediaText::PHOTO_NOT_SEEN)
    end

    it 'calls a person when the model of the agent sees no photos' do
      agent.update_columns(model: 'gpt-3.5-turbo') # rubocop:disable Rails/SkipsModelValidations

      respond(customer_sends(:image, text: 'Tem esse?'))

      expect(handoff).to have_attributes(reason: 'photo_unread')
      expect(run.problem).to eq('photo_not_accepted')
    end
  end

  context 'when the options are off' do
    let(:options) { {} }

    it 'answers only what has text, and reads what it always did' do
      respond(customer_sends(:audio))
      respond(customer_sends(:image))
      expect(requests).to be_empty
      expect(handoff).to be_nil

      respond(customer_sends(text: 'Oi'))
      expect(read).to eq([{ role: 'user', content: 'Oi' }])
      expect(requests.last[:system]).not_to include('## Audios, photos and PDFs')
    end

    it 'still answers the text followed by a photo' do
      message = customer_sends(text: 'Vocês abrem hoje?')
      customer_sends(:image)

      respond(message)

      expect(requests.size).to eq(1)
    end
  end

  context 'when the agent passes the conversation on' do
    let(:target) { create(:crm_ai_agent, account: account, name: 'Vendas', handoff_message: 'Já te chamam.') }

    before do
      agent.routes.create!(target_agent: target)
      allow(client).to receive(:chat) do |**request|
        requests << request
        next success('Certo!') if requests.size > 1

        success(nil, tool_calls: [{ id: '1', name: 'transfer_to_agent', arguments: { 'agent_id' => target.id.to_s, 'summary' => 'Compra' } }])
      end
    end

    it 'gives what was heard to the other one, even when it hears nothing itself' do
      respond(customer_sends(:audio))

      expect(requests.size).to eq(2)
      expect(read.last[:content]).to include('Quero um orçamento.')
    end

    it 'calls a person when the other one does not see the photo' do
      respond(customer_sends(:image))

      expect(requests.size).to eq(1)
      expect(handoff).to have_attributes(reason: 'photo_unread', crm_ai_agent: target)
    end

    it 'reads the photo once for both' do
      target.update!(see_images: true)
      allow(Crm::Ai::Photo).to receive(:from).and_call_original

      respond(customer_sends(:image))

      expect(Crm::Ai::Photo).to have_received(:from).once
      expect(read.last[:images].size).to eq(1)
    end
  end
end
