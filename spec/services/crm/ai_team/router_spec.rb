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
    ['Crie um agente para tirar dúvidas de preço', 'Ajuste o agente de atendimento Vendas para ser mais formal',
     'Quero um novo agente de IA', 'Deixe o agente de IA Vendas mais formal', 'Improve the AI agent Sales'].each do |text|
      expect(described_class.pick(text)).to eq('builder'), text
    end
  end

  it 'keeps questions about the people who attend with the Analista' do
    ['Quantas conversas cada agente atendeu?', 'Monte um relatório por agente', 'Qual o melhor agente da semana?',
     'Melhore o tempo de resposta dos agentes', 'Crie um relatório das conversas de cada agente',
     'Quantos agentes de IA responderam hoje?'].each do |text|
      expect(described_class.pick(text)).to eq('analyst'), text
    end
  end

  it 'sends anything else to the Analista' do
    expect(described_class.pick('Quantas conversas tivemos hoje?')).to eq('analyst')
    expect(described_class.pick('')).to eq('analyst')
  end
end
