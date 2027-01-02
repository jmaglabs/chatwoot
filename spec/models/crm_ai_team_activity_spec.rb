require 'rails_helper'

RSpec.describe CrmAiTeamActivity do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }

  it 'keeps a short summary and records the decision on a proposal' do
    activity = described_class.create!(account: account, agent_kind: 'prospector', kind: 'proposal', status: 'proposed',
                                       summary: "  Criar\n50 leads  #{'x' * 600}")

    expect(activity.summary).to start_with('Criar 50 leads')
    expect(activity.summary.length).to eq(500)
    expect(activity).to be_proposed

    activity.decide!('approved', user, created: 50)

    expect(activity.reload).to have_attributes(status: 'approved', decided_by_id: user.id, result: { 'created' => 50 })
    expect(activity.decided_at).to be_present
  end

  it 'accepts only the known agents, kinds and statuses' do
    activity = described_class.new(account: account, agent_kind: 'x', kind: 'y', status: 'z')

    expect(activity).not_to be_valid
    expect(activity.errors.attribute_names).to include(:agent_kind, :kind, :status)
  end

  it 'reaches outside the Chat only what is of the agents that work for every system' do
    rows = %w[analyst curator auditor assistant].index_with do |kind|
      described_class.create!(account: account, agent_kind: kind, kind: 'answer', status: 'done')
    end
    account_user = user.account_users.find_by!(account: account)

    expect(described_class.within_reach_of(account_user)).to match_array(rows.values)

    account_user.update!(systems: %w[social])
    expect(described_class.within_reach_of(account_user)).to match_array(rows.values_at('curator', 'auditor'))

    account_user.update!(role: :administrator)
    expect(described_class.within_reach_of(account_user)).to match_array(rows.values)
  end
end
