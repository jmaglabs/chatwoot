require 'rails_helper'

RSpec.describe Crm::Ai::ConversationModels do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:answered_by_agent) { create(:conversation, account: account, inbox: inbox) }
  let(:without_agent) { create_list(:conversation, 3, account: account) }
  let(:claude) { %w[anthropic claude-sonnet-5-5] }
  let(:sol) { %w[openai gpt-6.1-sol] }
  let(:models) { described_class.new(account) }

  before do
    create(:crm_ai_setting, :active, account: account)
    choose_main_ai(account, *claude)
    create(:crm_ai_provider_key, account: account, provider: sol.first)
    agent = create(:crm_ai_agent, account: account, provider: sol.first, model: sol.last)
    allow(CrmAiAgent).to receive(:entry_agents) { |inboxes| inboxes.include?(inbox) ? { inbox.id => agent } : {} }
  end

  it 'is the AI of the agent that answers in the conversation, else the main AI of the account' do
    expect(models.of([answered_by_agent.id, without_agent.first.id])).to eq(answered_by_agent.id => sol, without_agent.first.id => claude)
  end

  it 'tells how much of the conversations each AI reads' do
    expect(models.shares([answered_by_agent.id, *without_agent.map(&:id)])).to eq(claude => 0.75, sol => 0.25)
    expect(models.shares([])).to eq(claude => 1.0)
  end

  it 'follows the agent the conversation was passed to' do
    other = create(:crm_ai_agent, account: account, provider: 'openai', model: 'gpt-6-luna')
    CrmAiConversationAgent.create!(account: account, conversation: answered_by_agent, crm_ai_agent: other)
    allow(CrmAiAgent).to receive(:for_conversation).with(answered_by_agent).and_return(other)

    expect(models.of([answered_by_agent.id])).to eq(answered_by_agent.id => %w[openai gpt-6-luna])
  end

  it 'weighs the estimate of a reading by the AI of each conversation' do
    ids = [answered_by_agent.id, *without_agent.map(&:id)]
    ids.each { |id| create(:message, account: account, conversation: Conversation.find(id), inbox: Conversation.find(id).inbox, content: 'a' * 900) }
    cents = lambda do |list|
      Crm::Ai::SelfLearningEstimate.new(account, sample: Crm::Ai::ReadingSample.new(Conversation.where(id: list))).per_conversation_cents
    end

    expect(cents.call(ids)).to be_within(0.0001).of((cents.call([ids.first]) * 0.25) + (cents.call(ids.drop(1)) * 0.75))
    expect(cents.call([ids.first])).not_to eq(cents.call(ids.drop(1)))
  end
end
