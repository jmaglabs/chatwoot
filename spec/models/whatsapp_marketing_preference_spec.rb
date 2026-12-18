require 'rails_helper'

RSpec.describe WhatsappMarketingPreference do
  let(:contact) { create(:contact) }
  let(:now) { Time.zone.at(1_790_000_000) }

  def record(opted_out, at: now, phone_number_id: '1001', to: contact)
    described_class.record!(contact: to, phone_number_id: phone_number_id, opted_out: opted_out, changed_at: at)
  end

  it 'tells when the choice changed, and only then', :aggregate_failures do
    expect(record(true)).to be(true)
    expect(record(true, at: now + 1.minute)).to be(false)
    expect(described_class.opted_out?(contact)).to be(true)
    expect(record(false, at: now + 2.minutes)).to be(true)
    expect(described_class.opted_out?(contact)).to be(false)
  end

  it 'ignores an older event that arrives late', :aggregate_failures do
    record(false, at: now)
    expect(record(true, at: now - 1.minute)).to be(false)
    expect(described_class.opted_out?(contact)).to be(false)
  end

  it 'stays stopped while any number has a stop' do
    record(true, phone_number_id: '1001')
    record(false, phone_number_id: '2002')

    expect(described_class.opted_out?(contact.id)).to be(true)
  end

  it 'keeps the latest choice of each number when contacts are merged' do
    other = create(:contact, account: contact.account)
    record(false, at: now)
    record(true, at: now + 1.minute, to: other)
    record(true, at: now, phone_number_id: '2002', to: other)

    ContactMergeAction.new(account: contact.account, base_contact: contact, mergee_contact: other).perform

    expect(described_class.where(contact_id: contact.id).pluck(:phone_number_id, :opted_out)).to contain_exactly(['1001', true], ['2002', true])
  end
end
