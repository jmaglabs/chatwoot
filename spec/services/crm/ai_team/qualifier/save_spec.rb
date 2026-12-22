require 'rails_helper'

RSpec.describe Crm::AiTeam::Qualifier::Save do
  let(:account) { create(:account) }
  let(:contact) { create(:contact, account: account, contact_type: :lead, phone_number: '+5521966777001') }
  let(:lead) do
    { 'contact_id' => contact.id, 'score' => 82, 'temperature' => 'hot', 'segment' => 'Odontologia',
      'summary' => 'Clínica com 3 unidades.', 'reason' => 'Atende o perfil.' }
  end

  it 'writes the qualification on the contact and the temperature on the lead' do
    mark = CrmLeadMark.create!(account: account, contact: contact, active: true, origin: 'prospector', marked_at: Time.current)

    result = described_class.new(account).save([lead, { 'contact_id' => 0, 'score' => 50 }, { 'contact_id' => contact.id }])

    expect(result).to eq('qualified' => 1, 'contact_ids' => [contact.id])
    expect(contact.reload.additional_attributes['qualifier'])
      .to include('score' => 82, 'temperature' => 'hot', 'segment' => 'Odontologia', 'qualified_at' => be_present)
    expect(mark.reload).to have_attributes(temperature: 'hot', temperature_auto: true)
    expect(described_class.count_since(account, 1.minute.ago)).to eq(1)
  end

  it 'keeps a temperature a person chose and the record of the first contact' do
    mark = CrmLeadMark.create!(account: account, contact: contact, active: true, origin: 'prospector', marked_at: Time.current)
    mark.change_temperature!('cold')
    contact.update!(additional_attributes: { 'qualifier' => { 'first_contact_at' => '2026-12-20T10:00:00Z', 'score' => 10 } })

    described_class.new(account).save([lead])

    expect(mark.reload.temperature).to eq('cold')
    expect(contact.reload.additional_attributes['qualifier']).to include('score' => 82, 'first_contact_at' => '2026-12-20T10:00:00Z')
  end
end
