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

  it 'runs the self-learning and the instruction review of the account' do
    account = create(:account)
    learning = instance_double(Crm::Ai::SelfLearning, perform: 0)
    coach = instance_double(Crm::Ai::InstructionCoach, perform: 0)
    allow(Crm::Ai::SelfLearning).to receive(:new).with(account).and_return(learning)
    allow(Crm::Ai::InstructionCoach).to receive(:new).with(account).and_return(coach)

    Crm::Ai::SelfLearningAccountJob.perform_now(account.id)
    Crm::Ai::SelfLearningAccountJob.perform_now(0)

    expect(learning).to have_received(:perform).once
    expect(coach).to have_received(:perform).once
  end

  it 'records each part as a background run with what it read and suggested' do
    account = create(:account)
    learning = Crm::Ai::SelfLearning.new(account)
    coach = Crm::Ai::InstructionCoach.new(account)
    allow(Crm::Ai::SelfLearning).to receive(:new).with(account).and_return(learning)
    allow(Crm::Ai::InstructionCoach).to receive(:new).with(account).and_return(coach)
    allow(learning).to receive(:perform) do |run:|
      run.assign_attributes(items_processed: 42, items_created: 3)
      3
    end
    allow(coach).to receive(:perform) { |run:| run.skip!('off') && 0 }

    Crm::Ai::SelfLearningAccountJob.perform_now(account.id)

    expect(CrmAiBackgroundRun.where(account: account).order(:id).pluck(:kind, :status, :items_processed, :items_created, :skip_reason))
      .to eq([['self_learning', 'ok', 42, 3, nil], ['instruction_coach', 'skipped', 0, 0, 'off']])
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
