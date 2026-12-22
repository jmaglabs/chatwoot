require 'rails_helper'

RSpec.describe CrmAiTeamAgent do
  let(:account) { create(:account) }

  it 'gives the defaults until an administrator saves the agent' do
    agent = described_class.for(account, 'prospector')

    expect(agent).to be_new_record
    expect(agent).to have_attributes(enabled: true, autonomy: 'suggest', daily_limit: 20, monthly_limit: 300, business_hours_only: true)
    expect(agent).to be_suggest_only
    expect { described_class.for(account, 'nobody') }.to raise_error(ArgumentError)
  end

  it 'lists every agent in order, saved or not' do
    described_class.create!(account: account, kind: 'trainer', enabled: false)

    agents = described_class.all_for(account)

    expect(agents.map(&:kind)).to eq(described_class::KINDS)
    expect(agents.last.enabled).to be(false)
  end

  it 'validates the autonomy and the limits' do
    agent = described_class.new(account: account, kind: 'analyst', autonomy: 'x', daily_limit: -1, monthly_limit: 20_001)

    expect(agent).not_to be_valid
    expect(agent.errors.attribute_names).to include(:autonomy, :daily_limit, :monthly_limit)
  end
end
