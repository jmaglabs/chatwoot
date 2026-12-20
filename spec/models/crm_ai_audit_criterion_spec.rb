require 'rails_helper'

RSpec.describe CrmAiAuditCriterion do
  it 'turns the answer of the AI into points from 0 to 10, or nil when it does not apply' do
    score = described_class.new(scale: 'score')
    yes_no = described_class.new(scale: 'yes_no')

    expect([score.points_for(7), score.points_for('8.5'), score.points_for(14), score.points_for(nil), score.points_for('ótimo')])
      .to eq([7.0, 8.5, 10.0, nil, nil])
    expect([yes_no.points_for(true), yes_no.points_for('no'), yes_no.points_for(nil)]).to eq([10.0, 0.0, nil])
  end

  it 'limits the number of criteria of an account' do
    account = create(:account)
    CrmAiAuditCriterion::MAX_PER_ACCOUNT.times { |index| described_class.create!(account: account, name: "Critério #{index}") }

    expect(described_class.new(account: account, name: 'Mais um')).not_to be_valid
  end
end
