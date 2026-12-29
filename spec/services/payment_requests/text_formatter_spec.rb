require 'rails_helper'

# Fictitious codes only.
RSpec.describe PaymentRequests::TextFormatter do
  # The "*" of the receiver and of the link would pair with the "***" of the PIX.
  let(:pix_code) { build_pix_code(name: 'MP *LOJA_A') }
  let(:link) { 'https://pagamento.example.com/a_b*c?x=1&y=2' }
  let(:attributes) do
    { amount_cents: 60_000, description: 'Mensalidade de julho.', due_date: '2026-12-20', pix_code: pix_code,
      boleto_line: fake_boleto_line, payment_link: link }
  end

  def rendered(channel_type, extra = {})
    request = attributes.merge(extra)
    Messages::MarkdownRendererService.new(described_class.new(request).content, channel_type,
                                          verbatim: described_class.verbatim('payment_request' => request)).render
  end

  describe 'the codes the customer gets' do
    [
      [nil, 'Mensalidade de julho.'],
      ['{descricao}Caso tenha dúvidas, fale conosco.', 'Mensalidade de julho.'],
      ['Referente a {descricao}Obrigado', 'Multa de 2%'],
      ['✅{descricao}✅', 'Mensalidade (julho)'],
      ['{descricao}{descricao}', 'Julho.'],
      ['*Olá {descricao}', '**julho'],
      ['<!-- {descricao}', '<!-- julho'],
      ["{descricao}é\n<script> `x", '`~~julho']
    ].each do |template, description|
      Messages::MarkdownRendererService::CHANNEL_RENDERERS.each_key do |channel_type|
        it "are the same on #{channel_type} with #{template.inspect} and #{description.inspect}", :aggregate_failures do
          text = CGI.unescapeHTML(rendered(channel_type, message_template: template, description: description))

          expect(text).to include(pix_code)
          expect(text).to include(fake_boleto_line)
          expect(text).to include(link)
        end
      end
    end

    it 'are the same in a real message', :aggregate_failures do
      conversation = create(:conversation, inbox: create(:inbox, channel: create(:channel_sms)))
      content = described_class.new(attributes).content
      message = create(:message, conversation: conversation, account: conversation.account, inbox: conversation.inbox,
                                 message_type: :outgoing, content: content, content_attributes: { payment_request: attributes })

      expect(message.outgoing_content).to include(pix_code, link)
      # The saved text, which the team and the integrations read, has no escapes in the codes.
      expect(message.content).to include(pix_code, link)
    end
  end

  describe '#content' do
    def sentence(template, description)
      described_class.new(message_template: template, description: description, amount_cents: 1).content.split("\n\n", 3).last
    end

    it 'puts the description in bold only where the marks close', :aggregate_failures do
      expect(sentence('Referente a {descricao}, obrigado', 'Julho.')).to eq('Referente a **Julho.**, obrigado')
      expect(sentence('{descricao}Obrigado', 'Julho.')).to eq('Julho.Obrigado')
      expect(sentence('✅{descricao}', 'Julho.')).to eq('✅Julho.')
      expect(sentence('{descricao} {descricao}', 'Julho.')).to eq('**Julho.** **Julho.**')
    end

    it 'keeps the default text' do
      expect(sentence(nil, 'Julho')).to eq(
        'Esta solicitação de pagamento refere-se à: **Julho**. Caso necessite de suporte ou identifique alguma divergência, ' \
        'entre em contato antes de efetuar o pagamento.'
      )
    end
  end

  describe '#body' do
    def body(template)
      described_class.new(attributes.merge(message_template: template, description: 'd' * 300)).body
    end

    it 'shortens only the description, never the text or the due date', :aggregate_failures do
      [
        '{descricao}' * 4, '{descricao} ' * 4, '{descricao}' * 54,
        "#{'a' * 580} {descricao}!", "#{'a' * 560} {descricao} {descricao}!"
      ].each do |template|
        text = body(template)

        expect(text.length).to be <= 1024
        expect(text).to end_with("\n\nVencimento: 20/12/2026")
        expect(text).to include(template.split('{descricao}').last.to_s)
      end
    end

    it 'keeps the whole description when it fits' do
      expect(body(nil)).to include("*#{'d' * 300}*. Caso necessite")
    end
  end
end
