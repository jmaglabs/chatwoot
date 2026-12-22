require 'rails_helper'

RSpec.describe Crm::AiTeam::Router do
  it 'picks the agent by the words of the question' do
    expect(described_class.pick('Ache 50 clínicas odontológicas em Niterói com site')).to eq('prospector')
    expect(described_class.pick('Quem está esperando na fila?')).to eq('supervisor')
    expect(described_class.pick('Tem contatos duplicados?')).to eq('organizer')
    expect(described_class.pick('O que a IA não soube responder?')).to eq('trainer')
    expect(described_class.pick('O que os clientes mais perguntam?')).to eq('trainer')
    expect(described_class.pick('Quais as dúvidas mais frequentes?')).to eq('trainer')
  end

  it 'picks the Qualificador for scoring leads and the first contact' do
    expect(described_class.pick('Qualifique os leads novos')).to eq('qualifier')
    expect(described_class.pick('Prepare o primeiro contato com os leads quentes')).to eq('qualifier')
  end

  it 'picks the Criador de agentes for creating or adjusting an AI agent' do
    expect(described_class.pick('Crie um agente para tirar dúvidas de preço')).to eq('builder')
    expect(described_class.pick('Ajuste o agente Vendas para ser mais formal')).to eq('builder')
    expect(described_class.pick('Quero um novo agente de IA')).to eq('builder')
    expect(described_class.pick('Deixe o agente Vendas mais formal')).to eq('builder')
    expect(described_class.pick('Quantas conversas cada agente atendeu?')).to eq('analyst')
    expect(described_class.pick('Monte um relatório por agente')).to eq('analyst')
  end

  it 'sends anything else to the Analista' do
    expect(described_class.pick('Quantas conversas tivemos hoje?')).to eq('analyst')
    expect(described_class.pick('')).to eq('analyst')
  end
end
