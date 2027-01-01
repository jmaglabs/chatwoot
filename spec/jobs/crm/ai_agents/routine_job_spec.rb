require 'rails_helper'

RSpec.describe Crm::AiAgents::RoutineJob do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:crm_ai_agent, account: account) }
  # Monday, 08:10 in Sao Paulo.
  let(:now) { Time.utc(2026, 12, 21, 11, 10) }

  def routine(**attributes)
    CrmAiRoutine.create!({ account: account, user: admin, agent: agent, title: 'Ideias', request: 'Traga 3 ideias.',
                           frequency: 'weekly', weekday: 1, hour: 8, enabled: true }.merge(attributes))
  end

  it 'hands out the routines of the hour once, and only the ones switched on' do
    due = routine
    routine(enabled: false)
    routine(hour: 9)
    routine(weekday: 2)
    routine(frequency: 'monthly', month_day: 20)

    described_class.new.perform(now: now)
    described_class.new.perform(now: now + 20.minutes)

    expect(CrmAiDelivery.sole).to have_attributes(routine_id: due.id, title: 'Ideias', automatic: true)
    expect(due.reload.last_run_on).to eq(Date.new(2026, 12, 21))
  end

  it 'stops at the daily cap of deliveries and says so' do
    stub_const('CrmAiDelivery::MAX_AUTOMATIC_PER_DAY', 0)
    due = routine(frequency: 'daily')

    described_class.new.perform(now: now)

    expect(CrmAiDelivery.count).to eq(0)
    expect(due.reload.last_error).to eq('daily_limit')
  end

  it 'stops the routine of an agent when who saved it left the account' do
    due = routine(frequency: 'daily')
    AccountUser.find_by!(account: account, user: admin).destroy!

    described_class.new.perform(now: now)

    expect(CrmAiDelivery.count).to eq(0)
    expect(due.reload.last_error).to eq('saver_gone')
  end

  it 'asks the general agent as the person who saved it, in a chat of theirs' do
    central = instance_double(Crm::AiTeam::Central)
    allow(Crm::AiTeam::Central).to receive(:new).and_return(central)
    allow(central).to receive(:ask).and_return(CrmAiTeamMessage.new(status: 'ok'))
    due = routine(agent: nil, frequency: 'weekdays')

    described_class.new.perform(now: now)

    expect(central).to have_received(:ask).with(CrmAiTeamThread.sole, 'Traga 3 ideias.', agent_kind: 'coordinator')
    expect(due.reload).to have_attributes(thread_id: CrmAiTeamThread.sole.id, last_error: nil)
  end

  it 'does not ask the general agent for someone who is no longer an administrator' do
    due = routine(agent: nil, frequency: 'daily')
    AccountUser.find_by!(account: account, user: admin).update!(role: :agent)

    described_class.new.perform(now: now)

    expect(CrmAiTeamThread.count).to eq(0)
    expect(due.reload.last_error).to eq('not_allowed')
  end

  it 'gives up on a delivery lost by a restart' do
    lost = CrmAiDelivery.hand_out!(agent, title: 'Post', request: 'Escreva.')
    lost.update_columns(status: 'running', updated_at: 1.hour.ago) # rubocop:disable Rails/SkipsModelValidations

    described_class.new.perform

    expect(lost.reload).to have_attributes(status: 'failed', error_code: 'interrupted')
  end
end
