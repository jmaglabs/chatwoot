require 'rails_helper'

RSpec.describe Crm::Ai::SelfLearningJob do
  include ActiveJob::TestHelper

  it 'queues a run only for accounts with self-learning and the CRM AI on' do
    on = create(:crm_ai_setting, :active, self_learning_enabled: true)
    create(:crm_ai_setting, :active, self_learning_enabled: false)
    create(:crm_ai_setting, self_learning_enabled: true)

    expect { described_class.perform_now }.to have_enqueued_job(Crm::Ai::SelfLearningAccountJob).with(on.account_id).exactly(:once)
  end

  it 'queues a run when the account has no monthly limit (the limit is optional)' do
    unlimited = create(:crm_ai_setting, :active, self_learning_enabled: true, monthly_budget_cents: nil)

    expect { described_class.perform_now }.to have_enqueued_job(Crm::Ai::SelfLearningAccountJob).with(unlimited.account_id).exactly(:once)
  end

  it 'starts the daily reading in batches and runs the instruction review of the account' do
    account = create(:account)
    create(:crm_ai_setting, :active, account: account, self_learning_enabled: true)
    coach = instance_double(Crm::Ai::InstructionCoach, perform: 0)
    allow(Crm::Ai::InstructionCoach).to receive(:new).with(account).and_return(coach)

    expect { Crm::Ai::SelfLearningAccountJob.perform_now(account.id) }.to have_enqueued_job(Crm::Ai::DailyReadingJob).exactly(:once)
    # A reading still going from the day before goes on: no second one.
    expect { Crm::Ai::SelfLearningAccountJob.perform_now(account.id) }.not_to have_enqueued_job(Crm::Ai::DailyReadingJob)
    Crm::Ai::SelfLearningAccountJob.perform_now(0)

    expect(coach).to have_received(:perform).twice
    expect(CrmAiBackgroundRun.where(account: account, kind: 'self_learning').sole).to have_attributes(status: 'running')
  end

  it 'does not read on its own when the Curador only reads on request' do
    account = create(:account)
    create(:crm_ai_setting, :active, account: account, self_learning_enabled: true, self_learning_schedule: 'on_demand')
    allow(Crm::Ai::InstructionCoach).to receive(:new).with(account).and_return(instance_double(Crm::Ai::InstructionCoach, perform: 0))

    expect { Crm::Ai::SelfLearningAccountJob.perform_now(account.id) }.not_to have_enqueued_job(Crm::Ai::DailyReadingJob)
  end

  it 'leaves the reading to the daily round of the audit, which also learns' do
    account = create(:account)
    create(:crm_ai_setting, :active, account: account, self_learning_enabled: true)
    CrmAiAuditSetting.for!(account).update!(enabled: true)
    coach = instance_double(Crm::Ai::InstructionCoach, perform: 0)
    allow(Crm::Ai::InstructionCoach).to receive(:new).with(account).and_return(coach)

    expect { Crm::Ai::SelfLearningAccountJob.perform_now(account.id) }.not_to have_enqueued_job(Crm::Ai::DailyReadingJob)
    expect(coach).to have_received(:perform).once
  end

  it 'still starts the reading when the review fails' do
    account = create(:account)
    create(:crm_ai_setting, :active, account: account, self_learning_enabled: true)
    coach = instance_double(Crm::Ai::InstructionCoach)
    allow(coach).to receive(:perform).and_raise(StandardError, 'boom')
    allow(Crm::Ai::InstructionCoach).to receive(:new).with(account).and_return(coach)

    expect do
      expect { Crm::Ai::SelfLearningAccountJob.perform_now(account.id) }.to raise_error(StandardError, 'boom')
    end.to have_enqueued_job(Crm::Ai::DailyReadingJob).exactly(:once)

    # Sidekiq tries the review again after the reading ended: the day was already read.
    CrmAiBackgroundRun.find_by!(account: account, kind: 'self_learning').finish!
    expect do
      expect { Crm::Ai::SelfLearningAccountJob.perform_now(account.id) }.to raise_error(StandardError, 'boom')
    end.not_to have_enqueued_job(Crm::Ai::DailyReadingJob)
  end

  it 'skips the account when the AI agents module is off' do
    account = create(:account)
    account.disable_features!('ai_agents')
    allow(Crm::Ai::SelfLearning).to receive(:new)
    allow(Crm::Ai::InstructionCoach).to receive(:new)

    Crm::Ai::SelfLearningAccountJob.perform_now(account.id)

    expect(Crm::Ai::SelfLearning).not_to have_received(:new)
    expect(Crm::Ai::InstructionCoach).not_to have_received(:new)
  end
end
