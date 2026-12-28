require 'rails_helper'

# Dados fictícios.
RSpec.describe Lgpd::TextMasker do
  subject(:masker) do
    described_class.new(names: ['Ana Fictícia da Silva'], emails: ['ana.ficticia@example.com'], phones: ['+55 11 98888-7777'],
                        identifiers: ['cliente-ficticio-42'], locale: :pt_BR)
  end

  it 'masks the known values of the contact', :aggregate_failures do
    expect(masker.mask('Oi, aqui é a Ana Fictícia da Silva')).to eq('Oi, aqui é a [nome removido]')
    expect(masker.mask('ana, tudo bem?')).to eq('[nome removido], tudo bem?')
    expect(masker.mask('Silva confirmou')).to eq('[nome removido] confirmou')
    expect(masker.mask('ANA.FICTICIA@example.com')).to eq('[e-mail removido]')
    expect(masker.mask('meu zap 11 98888 7777')).to eq('meu zap [telefone removido]')
    expect(masker.mask('código cliente-ficticio-42')).to eq('código [identificador removido]')
  end

  it 'masks documents, e-mails, phones, CEP and addresses by pattern', :aggregate_failures do
    expect(masker.mask('CPF 123.456.789-09 e 12345678909')).to eq('CPF [documento removido] e [documento removido]')
    expect(masker.mask('CNPJ 12.345.678/0001-90')).to eq('CNPJ [documento removido]')
    expect(masker.mask('escreve pra outra@example.org')).to eq('escreve pra [e-mail removido]')
    expect(masker.mask('liga (21) 3333-4444 ou +55 81 99999-0000')).to eq('liga [telefone removido] ou [telefone removido]')
    expect(masker.mask('CEP 01310-100')).to eq('CEP [CEP removido]')
    expect(masker.mask('moro na Rua das Flores Fictícias, 123, Recife')).to eq('moro na [endereço removido], Recife')
  end

  it 'keeps words, dates, money and codes', :aggregate_failures do
    text = 'Pedido de 20/12/2026 por R$ 1.234,56, mariana não é ana? wamid.HBgM5511988887777FQIAERgS'
    expect(masker.mask(text)).to eq('Pedido de 20/12/2026 por R$ 1.234,56, mariana não é [nome removido]? wamid.HBgM5511988887777FQIAERgS')
    expect(masker.mask('Banana')).to eq('Banana')
  end

  it 'masks the longest identifier first' do
    masker = described_class.new(identifiers: %w[maria maria.fic], locale: 'pt_BR')

    expect(masker.mask('@maria.fic e @maria')).to eq('@[identificador removido] e @[identificador removido]')
  end

  it 'masks hashes and arrays deeply and keeps other values' do
    value = { 'nome' => 'Ana', 'itens' => ['cpf 123.456.789-09', 2], 'ok' => true, 'n' => nil }

    expect(masker.mask(value)).to eq('nome' => '[nome removido]', 'itens' => ['cpf [documento removido]', 2], 'ok' => true, 'n' => nil)
  end

  it 'changes nothing the second time' do
    once = masker.mask('Ana Fictícia, Rua Fictícia 10, 11 98888-7777, ana.ficticia@example.com, CPF 123.456.789-09')

    expect(masker.mask(once)).to eq(once)
    expect(masker.changed?(once)).to be(false)
  end
end
