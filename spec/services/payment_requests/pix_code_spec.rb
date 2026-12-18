require 'rails_helper'

RSpec.describe PaymentRequests::PixCode do
  it 'computes the CRC16/CCITT-FALSE of the BR Code' do
    expect(described_class.crc16('123456789')).to eq('29B1')
  end

  it 'reads the receiver name and key of a static code' do
    pix = described_class.new(build_pix_code(key: 'financeiro@example.com'))

    expect(pix).to be_valid
    expect(pix.merchant_name).to eq('LOJA EXEMPLO')
    expect(pix.key).to eq('financeiro@example.com')
  end

  it 'accepts a dynamic code, which has a URL and no key' do
    pix = described_class.new(build_pix_code(url: 'pix.example.com/qr/v2/abc123'))

    expect(pix).to be_valid
    expect(pix.key).to be_nil
  end

  it 'rejects a code with a wrong CRC, cut in the middle or that is not PIX' do
    code = build_pix_code

    expect(described_class.new("#{code[0...-4]}0000")).not_to be_valid
    expect(described_class.new(code[0, 40])).not_to be_valid
    expect(described_class.new('não é um código')).not_to be_valid
  end

  it 'finds the type of a PIX key' do
    expect(described_class.key_type_for('12345678909')).to eq('CPF')
    expect(described_class.key_type_for('12345678000199')).to eq('CNPJ')
    expect(described_class.key_type_for('financeiro@example.com')).to eq('EMAIL')
    expect(described_class.key_type_for('+5511999990000')).to eq('PHONE')
    expect(described_class.key_type_for('123e4567-e89b-12d3-a456-426614174000')).to eq('EVP')
    expect(described_class.key_type_for('123.456.789-09')).to be_nil
  end

  it 'removes the punctuation of CPF and CNPJ keys' do
    expect(described_class.normalize_key('123.456.789-09')).to eq('12345678909')
    expect(described_class.normalize_key('12.345.678/0001-99')).to eq('12345678000199')
    expect(described_class.normalize_key('financeiro@example.com')).to eq('financeiro@example.com')
  end
end
