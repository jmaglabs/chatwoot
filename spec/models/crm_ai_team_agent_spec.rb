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
    expect(agents.find { |agent| agent.kind == 'trainer' }.enabled).to be(false)
  end

  it 'validates the autonomy and the limits' do
    agent = described_class.new(account: account, kind: 'analyst', autonomy: 'x', daily_limit: -1, monthly_limit: 20_001)

    expect(agent).not_to be_valid
    expect(agent.errors.attribute_names).to include(:autonomy, :daily_limit, :monthly_limit)
  end

  it 'keeps the custom instructions short and adds them after the rules' do
    expect(described_class.instructions_section(account, 'analyst')).to be_nil

    agent = described_class.new(account: account, kind: 'analyst', custom_instructions: 'x' * 2_001)
    expect(agent).not_to be_valid
    expect(agent.errors.attribute_names).to include(:custom_instructions)

    agent.update!(custom_instructions: "  Fale sempre em reais.\r\nUse no máximo 3 tópicos.  ")
    expect(agent.custom_instructions).to eq("Fale sempre em reais.\nUse no máximo 3 tópicos.")
    section = described_class.instructions_section(account, 'analyst')
    expect(section).to include('Extra instructions of the company', 'never change the limits', 'Fale sempre em reais.')
    expect(described_class.instructions_section(account, 'qualifier')).to be_nil
  end

  it 'switches the Auditor with the daily audit' do
    auditor = described_class.for(account, 'auditor')
    expect(auditor).to be_auditor
    expect(auditor.switched_on?).to be(false)

    CrmAiAuditSetting.for!(account).update!(enabled: true)
    expect(auditor.switched_on?).to be(true)
    expect(described_class.for(account, 'analyst').switched_on?).to be(true)
  end
end
