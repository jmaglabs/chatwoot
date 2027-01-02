require 'rails_helper'

RSpec.describe MessageTemplatePreview do
  let(:templates) do
    [{ 'name' => 'aviso_exemplo', 'language' => 'pt_BR', 'status' => 'APPROVED', 'components' => [
      { 'type' => 'BODY', 'text' => 'Olá {{1}}' }, { 'type' => 'FOOTER', 'text' => 'Loja Exemplo' },
      { 'type' => 'BUTTONS', 'buttons' => [{ 'type' => 'QUICK_REPLY', 'text' => 'Sair' }] }
    ] }]
  end
  let(:channel) { create(:channel_whatsapp, message_templates: templates, sync_templates: false, validate_provider_config: false) }
  let(:conversation) { create(:conversation, account: channel.account, inbox: channel.inbox) }
  let(:params) { { 'name' => 'aviso_exemplo', 'language' => 'pt_BR', 'processed_params' => { 'body' => { '1' => 'Ana' } } } }
  let(:full_preview) do
    { 'name' => 'aviso_exemplo', 'language' => 'pt_BR', 'body' => 'Olá Ana', 'footer' => 'Loja Exemplo',
      'buttons' => [{ 'type' => 'quick_reply', 'text' => 'Sair' }] }
  end
  let(:badge) { { 'name' => 'aviso_exemplo', 'language' => 'pt_BR' } }

  def build_message(**attrs)
    build(:message, conversation: conversation, account: conversation.account, inbox: conversation.inbox, message_type: :outgoing,
                    content: 'Olá Ana', additional_attributes: { 'template_params' => params }, **attrs)
  end

  def create_legacy_message(**attrs)
    build_message(**attrs).tap do |message|
      message.save!
      message.update_columns(additional_attributes: message.additional_attributes.except('template_preview')) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  it 'keeps what was sent after the template changes at Meta' do
    message = build_message.tap(&:save!)
    channel.update!(message_templates: [])

    expect(Message.find(message.id).template_preview).to eq(full_preview)
    expect(message.additional_attributes['template_params']).to eq(params)
  end

  it 'stores the variables already rendered' do
    params['processed_params'] = { 'body' => { '1' => '{{ contact.name }}' } }
    conversation.contact.update!(name: 'Bia Exemplo')

    expect(build_message.tap(&:save!).template_preview['body']).to eq('Olá Bia Exemplo')
  end

  it 'discards a copy that came with the request' do
    message = build_message(additional_attributes: { 'template_preview' => { 'name' => 'falso' } }).tap(&:save!)

    expect(message.additional_attributes).not_to have_key('template_preview')
    expect(message.template_preview).to be_nil
  end

  it 'still creates the message when the copy fails' do
    allow(Whatsapp::TemplatePreviewService).to receive(:new).and_raise(StandardError)

    expect(build_message.tap(&:save!)).to be_persisted
  end

  it 'discards the copy of the request also when its own copy fails' do
    allow(Whatsapp::TemplatePreviewService).to receive(:new).and_raise(StandardError)
    message = build_message(additional_attributes: { 'template_params' => params, 'template_preview' => { 'body' => 'falso' } }).tap(&:save!)

    expect(message.reload.additional_attributes).to eq('template_params' => params)
  end

  it 'rebuilds an old message from the inbox templates without changing it' do
    message = create_legacy_message

    expect(message.template_preview).to eq(full_preview)
    expect(message.reload.additional_attributes).not_to have_key('template_preview')
  end

  it 'shows only the name on an old message whose template has another text now' do
    message = create_legacy_message(content: 'Oi, Ana')
    expect(message.template_preview).to eq(badge)
  end

  it 'shows only the name on an old message whose template is gone' do
    message = create_legacy_message
    channel.update!(message_templates: [])
    expect(message.reload.template_preview).to eq(badge)
  end

  it 'shows nothing on other messages' do
    expect(build_message(additional_attributes: {}).template_preview).to be_nil
    expect(build_message(private: true).template_preview).to be_nil
    expect(build_message(message_type: :incoming).template_preview).to be_nil
    expect(build_message(content_attributes: { deleted: true }).template_preview).to be_nil
  end

  it 'goes in the message payloads only when there is something to show' do
    expect(build_message.tap(&:save!).push_event_data[:template_preview]).to eq(full_preview)
    expect(build_message(additional_attributes: {}).tap(&:save!).push_event_data).not_to have_key(:template_preview)
  end

  # MachineWrittenText: the conversation shows the body of the copy as Markdown.
  context 'when a machine wrote the message' do
    let(:image) { '[foto](https://example.com/a.png)' }

    def machine_message(value, **attrs)
      params['processed_params'] = { 'body' => { '1' => value } }
      build_message(machine_written: true, **attrs).tap(&:save!)
    end

    it 'keeps an image as a link in the copy and the values as written' do
      message = machine_message("!#{image}")

      expect(message.template_preview).to eq(full_preview.merge('body' => "Olá #{image}"))
      expect(message.reload.additional_attributes['template_params']).to eq(params)
    end

    it 'keeps an image as it is in the copy of a person' do
      params['processed_params'] = { 'body' => { '1' => "!#{image}" } }

      expect(build_message.tap(&:save!).template_preview['body']).to eq("Olá !#{image}")
    end

    it 'keeps it a link whatever the values bring', :aggregate_failures do
      ["!<#{image}", "!'\"#{image}", "!!>#{image}", { "!#{image}" => 1 }].each do |value|
        body = machine_message(value).template_preview['body']

        expect(body).to include(image)
        expect(body).not_to include('![')
      end
    end

    it 'keeps it a link when the text of the template ends where the value starts' do
      templates.first['components'].first['text'] = 'Olá!{{1}}'

      expect(machine_message(image).template_preview['body']).to eq("Olá#{image}")
    end

    it 'keeps the links of the copy as they are' do
      templates.first['components'].last['buttons'] = [{ 'type' => 'URL', 'text' => 'Ver', 'url' => 'https://example.com/{{1}}' }]
      params['processed_params'] = { 'body' => { '1' => 'Ana' }, 'buttons' => [{ 'type' => 'url', 'parameter' => 'a![b]' }] }

      message = build_message(machine_written: true).tap(&:save!)

      expect(message.template_preview['buttons']).to eq([{ 'type' => 'url', 'text' => 'Ver', 'url' => 'https://example.com/a![b]' }])
    end

    it 'stores at least the name of the template, so the copy is never rebuilt from the values', :aggregate_failures do
      channel.update!(message_templates: [])
      machine = machine_message("!<#{image}", content: "Olá !<#{image}")
      person = build_message(content: "Olá !<#{image}").tap(&:save!)
      channel.update!(message_templates: templates)

      expect(Message.find(machine.id).template_preview).to eq(badge)
      expect(Message.find(person.id).template_preview['body']).to eq("Olá !#{image}")
    end

    it 'still creates the message when the copy fails, with the name of the template' do
      allow(Whatsapp::TemplatePreviewService).to receive(:new).and_raise(StandardError)

      expect(machine_message('Ana').reload.additional_attributes['template_preview']).to eq(badge)
    end

    it 'stores nothing on a message that is not a template' do
      message = build_message(machine_written: true, additional_attributes: { 'template_preview' => { 'body' => "!#{image}" } }).tap(&:save!)

      expect(message.reload.additional_attributes).to eq({})
    end

    # Its address comes with the values: the conversation loads it only when asked.
    context 'with media in the title' do
      let(:address) { 'https://example.com/arquivo' }

      def media_title(format, header = { 'media_url' => address })
        templates.first['components'].unshift({ 'type' => 'HEADER', 'format' => format })
        params['processed_params'] = { 'body' => { '1' => 'Ana' }, 'header' => header }
      end

      def title_of(message)
        Message.find(message.id).template_preview['header']
      end

      %w[IMAGE VIDEO DOCUMENT].each do |format|
        it "makes the #{format.downcase} wait for a click and keeps the values as written" do
          media_title(format)
          message = build_message(machine_written: true).tap(&:save!)

          expect(title_of(message)).to eq('type' => format.downcase, 'url' => address, 'load' => 'click')
          expect(message.reload.additional_attributes['template_params']).to eq(params)
        end
      end

      it 'does so in a message of the template type too' do
        media_title('IMAGE')

        expect(title_of(build_message(machine_written: true, message_type: :template).tap(&:save!))).to include('load' => 'click')
      end

      it 'shows it right away in the copy of a person' do
        media_title('IMAGE')

        expect(title_of(build_message.tap(&:save!))).to eq('type' => 'image', 'url' => address)
      end

      it 'decides it on the server, whatever copy comes with the request', :aggregate_failures do
        media_title('IMAGE')
        waiting = { 'template_params' => params, 'template_preview' => { 'header' => { 'type' => 'image', 'url' => address, 'load' => 'click' } } }
        showing = { 'template_params' => params, 'template_preview' => { 'header' => { 'type' => 'image', 'url' => address } } }

        expect(title_of(build_message(additional_attributes: waiting).tap(&:save!))).to eq('type' => 'image', 'url' => address)
        expect(title_of(build_message(machine_written: true, additional_attributes: showing).tap(&:save!))).to include('load' => 'click')
      end

      it 'marks nothing when the title has no address to load', :aggregate_failures do
        media_title('IMAGE', { 'media_url' => 'ftp://example.com/a.jpg', 'media_name' => 'a.jpg' })
        expect(title_of(build_message(machine_written: true).tap(&:save!))).to eq('type' => 'image', 'name' => 'a.jpg')

        templates.first['components'][0] = { 'type' => 'HEADER', 'format' => 'TEXT', 'text' => 'Aviso' }
        channel.update!(message_templates: templates)
        expect(title_of(build_message(machine_written: true).tap(&:save!))).to eq('type' => 'text', 'text' => 'Aviso')
      end
    end
  end
end
