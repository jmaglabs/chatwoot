require 'rails_helper'

RSpec.describe Crm::AiTeam::Prospector::Request do
  it 'reads the search, how many and what each company must have' do
    request = described_class.parse('Ache 50 clínicas odontológicas em Niterói com site e telefone')

    expect([request.query, request.count, request.need_site, request.need_phone])
      .to eq(['clínicas odontológicas em Niterói', 50, true, true])
  end

  it 'uses 20 by default, at most 50, and keeps only the words of the search' do
    expect(described_class.parse('prospecte restaurantes japoneses em Curitiba'))
      .to have_attributes(query: 'restaurantes japoneses em Curitiba', count: 20, need_site: false, need_phone: false)
    expect(described_class.parse('Liste 200 lojas de material de construção em BH.'))
      .to have_attributes(query: 'lojas de material de construção em BH', count: 50)
    expect(described_class.parse('Encontre 10 leads de academias em Campinas com telefone.'))
      .to have_attributes(query: 'academias em Campinas', count: 10, need_phone: true)
  end
end
