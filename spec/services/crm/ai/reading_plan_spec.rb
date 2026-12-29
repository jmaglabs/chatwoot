require 'rails_helper'

RSpec.describe Crm::Ai::ReadingPlan do
  include ActiveJob::TestHelper

  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:choice) { Crm::Ai::AccountProvider.new(account, provider: 'openai', model: 'gpt-6-luna') }

  before do
    create(:crm_ai_setting, :active, :with_api_key, account: account, self_learning_enabled: true)
  end

  def talk(days, status: :resolved, inbox: self.inbox, **)
    learning_conversation(account, at: days.days.ago, inbox: inbox, **).tap do |conversation|
      conversation.update_columns(status: Conversation.statuses[status]) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  def plan(limit: nil, choice: self.choice, only: 'learn')
    range = 30.days.ago..Time.current
    described_class.new(account, reading: Crm::Ai::SelfLearningRequest.targets(account, only: only, range: range, limit: limit),
                                 pending: Crm::Ai::PendingAnalysisTargets.new(account, period: range), choice: choice, only: only, limit: limit)
  end

  it 'counts each conversation once: to read, to find what is left to do, or both' do
    both = talk(1)
    only_pending = talk(2, human_reply: false)
    only_read = talk(3, status: :open)

    expect(plan).to have_attributes(count: 3, available: 3, together: [both.id], apart: [only_pending.id])
    expect(plan.reading_ids).to contain_exactly(both.id, only_read.id)
    expect(plan.reading.size).to eq(2)
  end

  it 'shares one limit, the newest first' do
    newest = talk(1, human_reply: false)
    middle = talk(2)
    talk(3)

    expect(plan(limit: 2)).to have_attributes(count: 2, available: 3, reading_ids: [middle.id], pending_ids: [newest.id, middle.id])
    expect(plan(limit: 2).reading.size).to eq(1)
  end

  it 'reads together also what an AI agent with another AI answers, as the reading uses the main AI' do
    both = [talk(1), talk(2, inbox: create(:inbox, account: account))]
    allow(CrmAiAgent).to receive(:entry_agents)
      .and_return(both.last.inbox_id => create(:crm_ai_agent, account: account, model: 'gpt-6.1-sol'))

    expect(plan).to have_attributes(together: match_array(both.map(&:id)), apart: [])
    expect(plan.details).to eq('provider' => 'openai', 'model' => 'gpt-6-luna', 'total' => 2, 'together' => 2)
  end

  it 'reads apart when the AI chosen for what is left to do is not the main one' do
    conversation = talk(1)
    other = Crm::Ai::AccountProvider.new(account, provider: 'openai', model: 'gpt-6.1-sol')

    expect(plan(choice: other)).to have_attributes(together: [], apart: [conversation.id])
  end

  it 'costs less than the two readings, in one estimate' do
    20.times { |index| talk(index + 1) }
    alone = Crm::Ai::PendingTokens.alone(plan.pending_ids)
    along = Crm::Ai::PendingTokens.along(plan.pending_ids, 'openai')
    expect(along.first).to be < alone.first

    allow(Crm::Ai::Pricing).to receive(:cost_cents) { |input_tokens:, **| input_tokens / 1000.0 }
    learning = Crm::Ai::SelfLearningEstimate.new(account, only: 'learn', sample: plan.reading.sample).payload(20)
    expect(plan.estimate[:total_cents]).to be_between(learning[:total_cents], learning[:total_cents] + (alone.first / 1000.0))
    expect(plan.estimate).to include(count: 20, cap_cents: be_within(0.02).of(plan.estimate[:total_cents] * 1.3))
  end

  it 'only looks for what is left to do when there is nothing to read, with the ceiling' do
    allow(Crm::Ai::Pricing).to receive(:cost_cents).and_return(2)
    talk(1, human_reply: false)
    run = plan.start!

    expect(run).to have_attributes(kind: 'pending_analysis', details: include('total' => 1, 'cap_cents' => 2.6))
    expect { plan.start! }.to raise_error(Crm::Ai::SelfLearningRequest::Busy)
  end

  it 'never goes with an analysis going on, and holds the next one until it ends' do
    conversation = talk(1)
    going = Crm::Ai::PendingAnalysisRun.start!(account, [conversation.id], choice: choice, user: nil)
    expect { plan.start! }.to raise_error(Crm::Ai::SelfLearningRequest::Busy)
    expect(CrmAiBackgroundRun.where(kind: 'self_learning')).to be_empty

    Crm::Ai::PendingAnalysisRun.stop!(going)
    run = plan.start!
    expect(CrmAiConversationAnalysis.sole.queued_run_id).to eq(run.id)
    expect(Crm::Ai::PendingAnalysisRun.start!(account, [conversation.id], choice: choice, user: nil)).to be_nil
    expect(CrmAiConversationAnalysis.sole.queued_run_id).to eq(run.id)
  end

  it 'has no AI to use without a choice' do
    talk(1)
    expect(plan(choice: nil)).to have_attributes(count: 1, together: [])
  end
end
