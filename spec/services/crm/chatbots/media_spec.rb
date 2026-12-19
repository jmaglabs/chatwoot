require 'rails_helper'

# Files and the WhatsApp template of a message block, from the customer's
# message to the outgoing message, with the real listener, jobs and queue.
RSpec.describe Crm::Chatbots::Media do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:channel) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:inbox) { channel.inbox }
  let(:contact) { create(:contact, account: account, name: 'Ana Souza') }
  let(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: inbox, source_id: '5511999990000') }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: contact_inbox) }
  let(:chatbot) { create(:crm_chatbot, account: account) }
  let(:run) { CrmChatbotRun.find_by!(conversation: conversation) }

  around { |example| travel_to(Time.zone.local(2026, 12, 19, 10)) { example.run } }

  def upload(name, type)
    Rack::Test::UploadedFile.new(Rails.root.join('spec/assets', name), type)
  end

  def media(name, type)
    described_class.to_block(described_class.attach!(chatbot, upload(name, type)))
  end

  def publish(*blocks)
    flow = { 'triggers' => [{ 'type' => 'any_message' }], 'start' => blocks.first['id'], 'blocks' => blocks }
    version = create(:crm_chatbot_version, chatbot: chatbot, flow: flow)
    chatbot.update!(published_version: version)
    chatbot.chatbot_inboxes.create!(inbox: inbox) unless chatbot.inboxes.include?(inbox)
  end

  def block(id, type, **details)
    { 'id' => id, 'type' => type }.merge(details.stringify_keys)
  end

  def work
    ours = ->(job) { job['job_class'].to_s.start_with?('Crm::') }
    due = ->(job) { ours.call(job) && (job[:at].nil? || job[:at] <= Time.current.to_f) }
    perform_enqueued_jobs(only: ours, at: Time.current) while enqueued_jobs.any?(&due)
  end

  def customer(text)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, sender: contact, content: text)
    travel 5.seconds
    work
  end

  def sent
    conversation.messages.reload.outgoing.order(:id).map do |message|
      [message.content, message.attachments.map { |item| [item.file_type, item.file.blob.filename.to_s] }]
    end
  end

  describe '.attach!' do
    it 'keeps a photo, an audio and a document in the chatbot', :aggregate_failures do
      expect(media('avatar.png', 'image/png')).to include('file_type' => 'image', 'name' => 'avatar.png')
      expect(media('sample.mp3', 'audio/mpeg')).to include('file_type' => 'audio')
      expect(media('sample.pdf', 'application/pdf')).to include('file_type' => 'file')
      expect(chatbot.files.count).to eq(3)
    end

    it 'refuses another kind of file, a big one or none', :aggregate_failures do
      expect { media('sample.mov', 'video/quicktime') }.to raise_error(described_class::Invalid, I18n.t('crm_chatbots.media.type'))
      stub_const("#{described_class}::MAX_BYTES", described_class::MAX_BYTES.merge('image' => 10))
      expect { media('avatar.png', 'image/png') }.to raise_error(described_class::Invalid, I18n.t('crm_chatbots.media.size', max: 0))
      expect { described_class.attach!(chatbot, nil) }.to raise_error(described_class::Invalid, I18n.t('crm_chatbots.media.missing'))
      empty = Rack::Test::UploadedFile.new(StringIO.new, 'image/png', original_filename: 'z.png')
      expect { described_class.attach!(chatbot, empty) }.to raise_error(described_class::Invalid, I18n.t('crm_chatbots.media.missing'))
      expect(chatbot.files.count).to eq(0)
    end

    it 'goes by what the file is, not by its name' do
      fake = Rack::Test::UploadedFile.new(Rails.root.join('spec/assets/sample.pdf'), 'image/png', original_filename: 'foto.png')
      expect(described_class.to_block(described_class.attach!(chatbot, fake))).to include('file_type' => 'file')
    end
  end

  it 'sends the file with its text, and an audio after its text', :aggregate_failures do
    photo = media('avatar.png', 'image/png')
    audio = media('sample.mp3', 'audio/mpeg')
    pdf = media('sample.pdf', 'application/pdf')
    publish(block('a', 'message', text: 'Cardápio, {{contact.first_name}}', media: photo, next: 'b'),
            block('b', 'message', text: 'Ouça', media: audio, next: 'c'),
            block('c', 'message', media: pdf, next: 'd'), block('d', 'end'))
    customer('oi')
    travel 10.seconds
    work

    expect(sent).to eq([['Cardápio, Ana', [%w[image avatar.png]]], ['Ouça', []], [nil, [%w[audio sample.mp3]]],
                        [nil, [%w[file sample.pdf]]]])
    expect(run.reload).to have_attributes(status: 'completed')
  end

  it 'sends only the text when the file left the chatbot' do
    photo = media('avatar.png', 'image/png')
    publish(block('a', 'message', text: 'Oi', media: photo, next: 'b'), block('b', 'message', media: photo))
    chatbot.files.attachments.each(&:purge)
    customer('oi')

    expect(sent).to eq([['Oi', []]])
  end

  describe 'outside the 24 hours of WhatsApp' do
    let(:template) do
      { 'inbox_id' => inbox.id, 'content' => 'Your package has been shipped. It will be delivered in {{1}} business days.',
        'template_params' => { 'name' => 'sample_shipping_confirmation', 'namespace' => '23423423_2342423_324234234_2343224',
                               'category' => 'SHIPPING_UPDATE', 'language' => 'en_US',
                               'processed_params' => { 'body' => { '1' => '{{contact.first_name}}' } } } }
    end

    def later(**details)
      publish(block('a', 'message', text: 'Oi', next: 'w'), block('w', 'wait', amount: 2, unit: 'days', next: 'b'),
              block('b', 'message', text: 'Ainda quer?', next: 'c', **details), block('c', 'end', text: 'Tchau'))
      customer('oi')
      travel 2.days + 1.minute
      Crm::Chatbots::TickJob.perform_now
      work
    end

    it 'sends the approved template of the block', :aggregate_failures do
      later(whatsapp_template: template)

      message = conversation.messages.outgoing.order(:id).last
      expect(conversation.messages.outgoing.count).to eq(2)
      expect(message.content).to eq('Your package has been shipped. It will be delivered in Ana business days.')
      expect(message.additional_attributes['template_params']).to include('name' => 'sample_shipping_confirmation',
                                                                          'processed_params' => { 'body' => { '1' => 'Ana' } })
      expect(CrmOutboundMessage.order(:id).last).to have_attributes(status: 'sent', source_type: 'chatbot')
    end

    {
      'without a template' => ->(_template) {},
      'with a value the customer lacks' => lambda { |template|
        template.deep_merge('template_params' => { 'processed_params' => { 'body' => { '1' => '{{contact.email}}' } } })
      },
      'with a template of another inbox' => ->(template) { template.merge('inbox_id' => template['inbox_id'] + 1) }
    }.each do |name, change|
      it "waits for the customer #{name}", :aggregate_failures do
        later(whatsapp_template: change.call(template))

        expect(conversation.messages.outgoing.count).to eq(1)
        expect(run.reload.state).to include('block' => 'b', 'phase' => 'held')
      end
    end
  end
end
