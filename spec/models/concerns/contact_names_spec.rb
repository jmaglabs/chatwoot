require 'rails_helper'

RSpec.describe ContactNames do
  let(:account) { create(:account) }
  let(:contact) { create(:contact, account: account, name: 'José Nasser') }

  it 'stores blank extra names as nil and trims the others' do
    contact.update!(internal_name: '  José   VIP centro ', whatsapp_name: '   ')

    expect(contact.reload).to have_attributes(internal_name: 'José VIP centro', whatsapp_name: nil)
  end

  it 'keeps the WhatsApp name apart without touching the contact name' do
    contact.remember_whatsapp_name!(' .volney Junqueira ')

    expect(contact.reload).to have_attributes(name: 'José Nasser', whatsapp_name: '.volney Junqueira')
  end

  it 'does not save again when the WhatsApp name did not change' do
    contact.remember_whatsapp_name!('Volney')

    expect { contact.remember_whatsapp_name!('Volney') }.not_to(change { contact.reload.updated_at })
  end

  it 'ignores a blank WhatsApp name' do
    contact.update!(whatsapp_name: 'Volney')
    contact.remember_whatsapp_name!('  ')

    expect(contact.reload.whatsapp_name).to eq('Volney')
  end

  it 'keeps the internal name out of the data sent to widgets and webhooks' do
    contact.update!(internal_name: 'Cliente VIP')

    expect(contact.push_event_data).not_to have_key(:internal_name)
    expect(contact.webhook_data).not_to have_key(:internal_name)
    expect(contact.agent_names_data).to eq(internal_name: 'Cliente VIP', whatsapp_name: nil)
  end
end
