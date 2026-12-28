require 'rails_helper'

RSpec.describe Crm::Chatbots::Choices do
  let(:titles) { %w[Vendas Suporte] }

  describe '.present' do
    def whatsapp(provider)
      build(:channel_whatsapp, provider: provider)
    end

    it 'uses buttons where the channel has them' do
      items = [{ 'title' => 'Vendas', 'value' => 'Vendas' }, { 'title' => 'Suporte', 'value' => 'Suporte' }]
      [whatsapp('whatsapp_cloud'), build(:channel_widget)].each do |channel|
        expect(described_class.present('Escolha', titles, channel)).to eq(['Escolha', { 'content_type' => 'input_select', 'items' => items }])
      end
    end

    it 'writes the numbers in the text everywhere else' do
      numbered = ["Escolha\n\n1. Vendas\n2. Suporte", {}]
      expect(described_class.present('Escolha', titles, whatsapp('waha'))).to eq(numbered)
      expect(described_class.present('Escolha', titles, build(:channel_email))).to eq(numbered)
      expect(described_class.present('Escolha', titles, build(:channel_api))).to eq(numbered)
    end

    it 'uses buttons and numbers on Instagram, which hides the buttons on a computer' do
      text, payload = described_class.present('Escolha', titles, build(:channel_instagram))
      expect(text).to eq("Escolha\n\n1. Vendas\n2. Suporte")
      expect(payload['items'].pluck('title')).to eq(titles)
      expect(described_class.present('Escolha', ['a' * 21], build(:channel_instagram)).last).to eq({})
    end

    it 'writes the numbers when the channel cannot show everything' do
      text, payload = described_class.present('a' * 1025, titles, whatsapp('whatsapp_cloud'))
      expect(text).to end_with('2. Suporte')
      expect(payload).to eq({})
    end
  end

  describe '.pick' do
    let(:options) { ['Falar com vendas', 'Suporte', '2ª via do boleto'].map { |title| { 'title' => title } } }

    def picked(*texts)
      described_class.pick(options, texts)&.fetch('title')
    end

    it 'understands the number, the title and a sentence with one title' do
      expect(picked('2')).to eq('Suporte')
      expect(picked('Opção 3')).to eq('2ª via do boleto')
      expect(picked('1.')).to eq('Falar com vendas')
      expect(picked('FALAR COM VENDAS')).to eq('Falar com vendas')
      expect(picked('quero suporte, por favor')).to eq('Suporte')
      expect(picked('oi', 'suporte', 'obrigado')).to eq('Suporte')
    end

    it 'does not guess' do
      expect(picked('4')).to be_nil
      expect(picked('0')).to be_nil
      expect(picked('suporte ou falar com vendas?')).to be_nil
      expect(picked('tenho 2 boletos')).to be_nil
      expect(picked('')).to be_nil
      expect(picked).to be_nil
    end
  end
end
