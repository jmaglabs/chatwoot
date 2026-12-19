require 'rails_helper'

RSpec.describe Crm::Chatbots::Answer do
  let(:account) { create(:account, locale: 'pt_BR') }

  def read(type, *texts)
    described_class.read(type, texts, account: account)
  end

  it 'keeps everything that was written in a free text' do
    expect(read('text', ' Ana ', '', 'Souza')).to eq("Ana\nSouza")
    expect(read('text', ' ')).to be_nil
  end

  it 'reads numbers the way people write them' do
    expect(read('number', 'R$ 1.234,56')).to eq(1234.56)
    expect(read('number', '1,234.56')).to eq(1234.56)
    expect(read('number', '1.500')).to eq(1500)
    expect(read('number', '2,5')).to eq(2.5)
    expect(read('number', 'tenho 10 anos')).to eq(10)
    expect(read('number', 'entre 10 e 20')).to be_nil
    expect(read('number', 'dez')).to be_nil
  end

  it 'reads an email inside a sentence' do
    expect(read('email', 'é o Ana@Exemplo.com.br')).to eq('ana@exemplo.com.br')
    expect(read('email', 'ana@exemplo')).to be_nil
  end

  it 'reads a phone with the area code' do
    expect(read('phone', '(11) 98765-4321')).to eq('+5511987654321')
    expect(read('phone', 'não tenho')).to be_nil
  end

  it 'checks the digits of the CPF' do
    expect(read('cpf', '529.982.247-25')).to eq('529.982.247-25')
    expect(read('cpf', '52998224725')).to eq('529.982.247-25')
    expect(read('cpf', '529.982.247-26')).to be_nil
    expect(read('cpf', '111.111.111-11')).to be_nil
  end

  it 'reads dates day first' do
    travel_to(Time.zone.local(2026, 12, 19)) do
      expect(read('date', '25/12/2026')).to eq('2026-12-25')
      expect(read('date', 'dia 3-2-85')).to eq('1985-02-03')
      expect(read('date', '25/12')).to eq('2026-12-25')
      expect(read('date', '2027-01-31')).to eq('2027-01-31')
      expect(read('date', '31/02/2026')).to be_nil
      expect(read('date', 'amanhã')).to be_nil
    end
  end

  it 'looks at the last message first' do
    expect(read('number', '5', 'não, 6', 'obrigado')).to eq(6)
  end
end
