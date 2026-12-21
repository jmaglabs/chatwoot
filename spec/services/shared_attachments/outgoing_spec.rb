require 'rails_helper'

RSpec.describe SharedAttachments::Outgoing do
  let(:message) { create(:message, message_type: :outgoing, content: nil) }

  def outgoing(attributes)
    message.attachments.create!(account_id: message.account_id, **attributes)
    described_class.for(message.reload)
  end

  it 'is nil for a message without location or contact' do
    expect(described_class.for(message)).to be_nil
    expect(outgoing(file_type: :fallback, external_url: 'https://example.com')).to be_nil
  end

  it 'writes small coordinates as plain decimals' do
    place = outgoing(file_type: :location, coordinates_lat: 0.00001, coordinates_long: -0.00002)
    expect([place.latitude_text, place.longitude_text]).to eq(%w[0.0000100 -0.0000200])
  end

  it 'has a title and an address for the channels that require them' do
    message.account.update!(locale: 'pt_BR')
    place = outgoing(file_type: :location, coordinates_lat: -23.5, coordinates_long: -46.6)
    expect([place.title, place.address_line]).to eq(['Localização', '-23.5000000, -46.6000000'])

    place.instance_variable_get(:@meta)['address'] = 'Praça da Sé'
    expect([place.title, place.address_line]).to eq(['Praça da Sé', '-23.5000000, -46.6000000'])
  end

  it 'writes the vCard with what the agent marked, and nobody can add lines to it' do
    card = outgoing(file_type: :contact, fallback_title: '+5511988887777',
                    meta: { firstName: 'Maria', lastName: "Souza; Lima\nTEL:999", email: 'maria@example.com', company: 'Pães, Doces' })

    expect(card.vcard.split("\n")).to eq(
      ['BEGIN:VCARD', 'VERSION:3.0', 'N:Souza\\; Lima TEL:999;Maria;;;', 'FN:Maria Souza\\; Lima TEL:999', 'ORG:Pães\\, Doces;',
       'TEL;type=CELL;type=VOICE:+5511988887777', 'EMAIL:maria@example.com', 'END:VCARD']
    )
  end
end
