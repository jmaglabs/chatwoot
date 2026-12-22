require 'rails_helper'

RSpec.describe Crm::AiTeam::Qualifier::Request do
  it 'reads a request to qualify, with 10 leads by default and at most 20' do
    expect(described_class.parse('Qualifique os leads da última busca'))
      .to have_attributes(mode: :qualify, count: 10, last_search: true, again: false, temperatures: [])
    expect(described_class.parse('Qualifique 15 leads novos')).to have_attributes(count: 15, last_search: false)
    expect(described_class.parse('Qualifique 80 leads').count).to eq(20)
    expect(described_class.parse('Qualify 10 leads again')).to have_attributes(count: 10, again: true)
  end

  it 'reads a first contact, with the temperatures asked' do
    request = described_class.parse('Prepare o primeiro contato com 30 leads quentes e mornos')

    expect(request).to have_attributes(mode: :first_contact, count: 30, temperatures: %w[hot warm])
    expect(request).to be_first_contact
    expect(described_class.parse('Enviar o modelo boas_vindas para os leads frios'))
      .to have_attributes(mode: :first_contact, count: 20, temperatures: ['cold'])
    expect(described_class.parse('Primeiro contato com 90 leads').count).to eq(50)
  end
end
