require 'rails_helper'

RSpec.describe LgpdRequest do
  let(:account) { create(:account) }

  it 'sets the 15-day deadline and the closing date', :aggregate_failures do
    request = described_class.create!(account: account, kind: 'access', received_on: Date.new(2026, 12, 1))
    expect(request.due_on).to eq(Date.new(2026, 12, 16))
    expect(request.closed_at).to be_nil

    request.update!(status: 'done')
    expect(request.closed_at).to be_present

    request.update!(status: 'in_progress')
    expect(request.closed_at).to be_nil
  end

  it 'refuses a future date, an unknown kind and a contact of another account', :aggregate_failures do
    expect(described_class.new(account: account, kind: 'access', received_on: 1.week.from_now.to_date)).not_to be_valid
    expect(described_class.new(account: account, kind: 'delete_all', received_on: Time.zone.today)).not_to be_valid
    expect(described_class.new(account: account, kind: 'access', received_on: Time.zone.today, contact_id: create(:contact).id)).not_to be_valid
  end

  it 'shows the days left while open' do
    request = described_class.create!(account: account, kind: 'correction', received_on: Date.new(2026, 12, 10))

    expect(request.as_payload(Date.new(2026, 12, 20))).to include(days_left: 5, due_on: '2026-12-25')
  end
end
