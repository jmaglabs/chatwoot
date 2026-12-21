require 'rails_helper'

RSpec.describe Whatsapp::Templates::FormBuilder do
  let(:form) do
    {
      name: 'atualizacao_pedido', language: 'pt_BR', category: 'UTILITY',
      header: { format: 'TEXT', text: 'Pedido {{1}}', example: '123' },
      body: { text: 'Olá {{1}}, seu pedido sai {{2}}.', examples: %w[Ana amanhã] },
      footer: { text: 'Loja [TESTE]' },
      buttons: [
        { type: 'URL', text: 'Ver pedido', url: 'https://loja.example.com/p/{{1}}', example: 'https://loja.example.com/p/123' },
        { type: 'QUICK_REPLY', text: 'Falar com atendente' },
        { type: 'PHONE_NUMBER', text: 'Ligar', phone_number: '+5511900000000' },
        { type: 'COPY_CODE', example: 'CUPOM10' }
      ]
    }
  end

  def messages(builder)
    builder.errors.pluck(:message)
  end

  it 'builds the Meta body with positional samples, quick replies first' do
    builder = described_class.new(form)

    expect(builder).to be_valid
    expect(builder.payload).to eq(
      name: 'atualizacao_pedido', language: 'pt_BR', category: 'UTILITY',
      components: [
        { type: 'HEADER', format: 'TEXT', text: 'Pedido {{1}}', example: { header_text: ['123'] } },
        { type: 'BODY', text: 'Olá {{1}}, seu pedido sai {{2}}.', example: { body_text: [%w[Ana amanhã]] } },
        { type: 'FOOTER', text: 'Loja [TESTE]' },
        { type: 'BUTTONS', buttons: [
          { type: 'QUICK_REPLY', text: 'Falar com atendente' },
          { type: 'URL', text: 'Ver pedido', url: 'https://loja.example.com/p/{{1}}', example: ['https://loja.example.com/p/123'] },
          { type: 'PHONE_NUMBER', text: 'Ligar', phone_number: '+5511900000000' },
          { type: 'COPY_CODE', example: 'CUPOM10' }
        ] }
      ]
    )
  end

  it 'adds the call permission request component and leaves the buttons out' do
    builder = described_class.new(form.merge(call_permission: true, header: { format: 'NONE' }))

    expect(builder).to be_valid
    expect(builder.components.pluck(:type)).to eq(%w[BODY FOOTER call_permission_request])
  end

  it 'refuses a call permission request with a media header or header variables' do
    with_variable = described_class.new(form.merge(call_permission: true))
    with_image = described_class.new(form.merge(call_permission: true, header: { format: 'IMAGE' }), header_handle: 'h')

    [with_variable, with_image].each do |builder|
      expect(messages(builder)).to include(I18n.t('whatsapp_templates.errors.call_permission_header'))
    end
  end

  it 'uses the sample handle in a media header and asks for it when missing' do
    image = form.merge(header: { format: 'IMAGE' })

    expect(described_class.new(image, header_handle: '4::aGFuZGxl').components.first)
      .to eq(type: 'HEADER', format: 'IMAGE', example: { header_handle: ['4::aGFuZGxl'] })
    expect(messages(described_class.new(image))).to eq([I18n.t('whatsapp_templates.errors.header_sample_required')])
  end

  it 'builds an authentication template with only the options Meta allows' do
    builder = described_class.new({ name: 'codigo_acesso', language: 'pt_BR', category: 'AUTHENTICATION',
                                    body: { text: 'ignored', add_security_recommendation: true },
                                    footer: { code_expiration_minutes: '10' }, buttons: form[:buttons] })

    expect(builder).to be_valid
    expect(builder.components).to eq([
                                       { type: 'BODY', add_security_recommendation: true },
                                       { type: 'FOOTER', code_expiration_minutes: 10 },
                                       { type: 'BUTTONS', buttons: [{ type: 'OTP', otp_type: 'COPY_CODE' }] }
                                     ])
    expect(messages(described_class.new({ name: 'x', language: 'pt_BR', category: 'AUTHENTICATION', footer: { code_expiration_minutes: 91 } })))
      .to eq([I18n.t('whatsapp_templates.errors.code_expiration', min: 1, max: 90)])
  end

  it 'explains each rule Meta would refuse', :aggregate_failures do
    expect(messages(described_class.new(form.merge(name: 'Atualização Pedido')))).to eq([I18n.t('whatsapp_templates.errors.name_format')])
    expect(messages(described_class.new(form.merge(category: 'OTHER')))).to eq([I18n.t('whatsapp_templates.errors.category_invalid')])
    expect(messages(described_class.new(form.merge(language: 'portugues')))).to eq([I18n.t('whatsapp_templates.errors.language_format')])

    body_cases = {
      { text: 'Olá {{2}}!', examples: ['Ana'] } => I18n.t('whatsapp_templates.errors.variable_order', count: 1),
      { text: 'Olá {{nome}}!', examples: ['Ana'] } => I18n.t('whatsapp_templates.errors.variable_format'),
      { text: 'Olá {{1}}{{2}}!', examples: %w[a b] } => I18n.t('whatsapp_templates.errors.adjacent_variables'),
      { text: 'Olá {{1}} e {{2}}!', examples: ['Ana'] } => I18n.t('whatsapp_templates.errors.samples_required'),
      { text: 'Olá {{1}}', examples: ['Ana'] } => I18n.t('whatsapp_templates.errors.edge_variables'),
      { text: '{{1}}, olá', examples: ['Ana'] } => I18n.t('whatsapp_templates.errors.edge_variables'),
      { text: 'a' * 1025 } => I18n.t('whatsapp_templates.errors.too_long', count: 1024),
      { text: ' ' } => I18n.t('whatsapp_templates.errors.required')
    }
    body_cases.each { |body, message| expect(messages(described_class.new(form.merge(body: body)))).to eq([message]) }

    expect(messages(described_class.new(form.merge(footer: { text: 'Até {{1}}' })))).to eq([I18n.t('whatsapp_templates.errors.footer_variables')])
    expect(messages(described_class.new(form.merge(header: { format: 'TEXT', text: '{{1}} e {{2}}', example: 'a' }))))
      .to eq([I18n.t('whatsapp_templates.errors.too_many_variables', count: 1)])
  end

  it 'checks the buttons', :aggregate_failures do
    three_links = Array.new(3) { { type: 'URL', text: 'Site', url: 'https://example.com' } }
    expect(messages(described_class.new(form.merge(buttons: three_links)))).to eq([I18n.t('whatsapp_templates.errors.too_many_url', count: 2)])

    bad = [
      { type: 'URL', text: 'Site', url: 'example.com' },
      { type: 'URL', text: 'Site', url: 'https://example.com/{{1}}/x' },
      { type: 'PHONE_NUMBER', text: 'Ligar', phone_number: '11 9000-0000' },
      { type: 'QUICK_REPLY', text: 'a' * 41 },
      { type: 'COPY_CODE', example: 'a' * 21 },
      { type: 'FLOW', text: 'x' }
    ]
    expect(messages(described_class.new(form.merge(buttons: bad)))).to eq([
                                                                            I18n.t('whatsapp_templates.errors.url_format'),
                                                                            I18n.t('whatsapp_templates.errors.url_variable'),
                                                                            I18n.t('whatsapp_templates.errors.phone_format'),
                                                                            I18n.t('whatsapp_templates.errors.too_long', count: 40),
                                                                            I18n.t('whatsapp_templates.errors.too_long', count: 20),
                                                                            I18n.t('whatsapp_templates.errors.button_type')
                                                                          ])
  end

  it 'keeps the name and language of the template being edited' do
    builder = described_class.new(form.merge(name: 'Outro Nome', language: 'en'), editing: { 'name' => 'antigo', 'language' => 'pt_BR' })

    expect(builder).to be_valid
    expect(builder.payload).to include(name: 'antigo', language: 'pt_BR')
  end
end
