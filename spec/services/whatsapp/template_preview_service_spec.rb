require 'rails_helper'

RSpec.describe Whatsapp::TemplatePreviewService do
  let(:components) { [] }
  let(:template) do
    { 'name' => 'pedido_exemplo', 'language' => 'pt_BR', 'status' => 'APPROVED', 'components' => components }
  end
  let(:channel) { instance_double(Channel::Whatsapp, message_templates: [template]) }
  let(:processed_params) { {} }
  let(:template_params) { { 'name' => 'pedido_exemplo', 'language' => 'pt_br', 'processed_params' => processed_params } }

  def preview
    described_class.new(channel: channel, template_params: template_params).perform
  end

  context 'with text in every part' do
    let(:components) do
      [{ 'type' => 'HEADER', 'format' => 'TEXT', 'text' => 'Pedido {{1}}' },
       { 'type' => 'BODY', 'text' => 'Olá {{1}}, total {{2}}.' },
       { 'type' => 'FOOTER', 'text' => 'Loja Exemplo' },
       { 'type' => 'BUTTONS', 'buttons' => [
         { 'type' => 'URL', 'text' => 'Ver pedido', 'url' => 'https://loja.example.com/p/{{1}}' },
         { 'type' => 'COPY_CODE', 'text' => 'Copiar código' },
         { 'type' => 'PHONE_NUMBER', 'text' => 'Ligar', 'phone_number' => '+5511900000000' },
         { 'type' => 'QUICK_REPLY', 'text' => 'Sair' },
         { 'type' => 'FLOW', 'text' => 'Abrir formulário', 'flow_id' => '1' }
       ] }]
    end
    let(:processed_params) do
      { 'header' => { '1' => '42' },
        'body' => { '1' => 'Ana', '2' => { 'type' => 'currency', 'fallback_value' => 'R$ 10,00', 'code' => 'BRL', 'amount_1000' => 10_000 } },
        'buttons' => [{ 'type' => 'url', 'parameter' => 'abc' }, { 'type' => 'copy_code', 'parameter' => 'PROMO10' }] }
    end

    it 'fills the variables of each part' do
      expect(preview).to eq(
        'name' => 'pedido_exemplo', 'language' => 'pt_br',
        'header' => { 'type' => 'text', 'text' => 'Pedido 42' },
        'body' => 'Olá Ana, total R$ 10,00.', 'footer' => 'Loja Exemplo',
        'buttons' => [
          { 'type' => 'url', 'text' => 'Ver pedido', 'url' => 'https://loja.example.com/p/abc' },
          { 'type' => 'copy_code', 'text' => 'Copiar código', 'code' => 'PROMO10' },
          { 'type' => 'phone', 'text' => 'Ligar', 'phone' => '+5511900000000' },
          { 'type' => 'quick_reply', 'text' => 'Sair' },
          { 'type' => 'flow', 'text' => 'Abrir formulário' }
        ]
      )
    end

    it 'does not change the params it receives' do
      template_params['processed_params'] = { '1' => 'Ana' }
      expect { preview }.not_to(change(template_params, :deep_dup))
    end

    it 'keeps the placeholder and drops the address when a variable has no value' do
      template_params['processed_params'] = nil
      expect(preview['body']).to eq('Olá {{1}}, total {{2}}.')
      expect(preview['buttons'].first).to eq('type' => 'url', 'text' => 'Ver pedido')
    end
  end

  context 'with a button that is not an http address' do
    let(:components) { [{ 'type' => 'BUTTONS', 'buttons' => [{ 'type' => 'URL', 'text' => 'Abrir', 'url' => 'javascript:alert(1)' }] }] }

    it 'shows the button without the address' do
      expect(preview['buttons']).to eq([{ 'type' => 'url', 'text' => 'Abrir' }])
    end
  end

  context 'with an authentication template' do
    let(:components) do
      [{ 'type' => 'BUTTONS',
         'buttons' => [{ 'type' => 'URL', 'text' => 'Copiar código',
                         'url' => 'https://www.whatsapp.com/otp/code/?otp_type=COPY_CODE&code=otp{{1}}' }] }]
    end
    let(:processed_params) { { 'buttons' => [{ 'type' => 'url', 'parameter' => '123456' }] } }

    it 'shows a copy button, not the internal WhatsApp link' do
      expect(preview['buttons']).to eq([{ 'type' => 'copy_code', 'text' => 'Copiar código', 'code' => '123456' }])
    end
  end

  %w[IMAGE VIDEO DOCUMENT].each do |format|
    context "with a #{format} header" do
      let(:components) { [{ 'type' => 'HEADER', 'format' => format }] }
      let(:processed_params) do
        { 'header' => { 'media_url' => 'https://arquivos.example.com/um arquivo.pdf', 'media_type' => format.downcase, 'media_name' => 'exemplo.pdf' } }
      end

      it 'describes the file that was sent' do
        expect(preview['header']).to eq('type' => format.downcase, 'url' => 'https://arquivos.example.com/um%20arquivo.pdf', 'name' => 'exemplo.pdf')
      end
    end
  end

  context 'with a location header' do
    let(:components) { [{ 'type' => 'HEADER', 'format' => 'LOCATION' }] }
    let(:processed_params) { { 'header' => { 'location' => { 'latitude' => '-23.5', 'longitude' => '-46.6', 'name' => 'Loja Exemplo' } } } }

    it 'describes the place' do
      expect(preview['header']).to eq('type' => 'location', 'latitude' => '-23.5', 'longitude' => '-46.6', 'name' => 'Loja Exemplo')
    end
  end

  it 'is nil when the inbox does not have the template' do
    template['language'] = 'en_US'
    expect(preview).to be_nil
  end
end
