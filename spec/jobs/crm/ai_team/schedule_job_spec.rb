require 'rails_helper'

RSpec.describe Crm::AiTeam::ScheduleJob do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account, role: :administrator) }
  let(:thread) { CrmAiTeamThread.create!(account: account, user: user) }
  let(:central) { instance_double(Crm::AiTeam::Central, ask: nil) }
  # 08:10 in Sao Paulo.
  let(:now) { Time.utc(2026, 12, 21, 11, 10) }

  before { allow(Crm::AiTeam::Central).to receive(:new).and_return(central) }

  it 'answers the schedules of the hour once a day, in their chat' do
    due = CrmAiTeamSchedule.create!(account: account, user: user, thread: thread, agent_kind: 'analyst', prompt: 'Resumo de ontem', hour: 8)
    CrmAiTeamSchedule.create!(account: account, user: user, agent_kind: 'analyst', prompt: 'Outro', hour: 9)
    CrmAiTeamSchedule.create!(account: account, user: user, agent_kind: 'analyst', prompt: 'Desligado', hour: 8, enabled: false)

    described_class.new.perform(now: now)
    described_class.new.perform(now: now + 20.minutes)

    expect(central).to have_received(:ask).once.with(thread, 'Resumo de ontem', agent_kind: 'analyst')
    expect(due.reload.last_run_on).to eq(Date.new(2026, 12, 21))
  end

  it 'opens a new chat when the old one is gone' do
    schedule = CrmAiTeamSchedule.create!(account: account, user: user, agent_kind: 'analyst', prompt: 'Resumo', hour: 8)

    described_class.new.perform(now: now)

    expect(schedule.reload.thread).to be_present
    expect(central).to have_received(:ask).with(schedule.thread, 'Resumo', agent_kind: 'analyst')
  end

  it 'skips people who left the account and accounts with the module off' do
    CrmAiTeamSchedule.create!(account: account, user: user, agent_kind: 'analyst', prompt: 'Resumo', hour: 8)
    account.disable_features!('ai_agents')
    described_class.new.perform(now: now)

    account.enable_features!('ai_agents')
    AccountUser.find_by(account: account, user: user).destroy!
    described_class.new.perform(now: now)

    expect(central).not_to have_received(:ask)
  end
end
