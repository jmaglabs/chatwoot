require 'rails_helper'

RSpec.describe Crm::Ai::SelfLearningEstimate do
  let(:account) { create(:account) }
  let!(:setting) { create(:crm_ai_setting, :active, account: account, self_learning_enabled: true, self_learning_confirm_cents: 100) }

  # A conversation the customer took part in (or not), with so many characters of text.
  def conversation_of(chars, customer: true)
    conversation = create(:conversation, account: account)
    create(:message, conversation: conversation, account: account, inbox: conversation.inbox, content: 'a' * chars,
                     message_type: customer ? :incoming : :outgoing)
    conversation
  end

  def sample
    Crm::Ai::ReadingSample.new(account.conversations)
  end

  # What the estimate asked the price of: [input, output] tokens of each call.
  def priced
    calls = []
    allow(Crm::Ai::Pricing).to receive(:cost_cents) do |input_tokens:, output_tokens:, **|
      calls << [input_tokens, output_tokens]
      0.25
    end
    yield
    calls
  end

  it 'multiplies the price of a reading by the conversations, with a ceiling above it' do
    allow(Crm::Ai::Pricing).to receive(:cost_cents).and_return(0.3)
    create(:crm_ai_usage, account: account, feature: 'agent', cost_cents: 9)

    payload = described_class.new(account).payload(100)

    expect(payload).to include(count: 100, per_conversation_cents: 0.3, total_cents: 30.0, cap_cents: 39.0, confirm_cents: 100,
                               needs_confirmation: false, over_budget: false, audits: false, remaining_cents: 9_991.0)
  end

  it 'follows the text of the conversations and not the cost of the past readings' do
    create_list(:crm_ai_usage, 3, account: account, feature: 'self_learning', cost_cents: 0.001)
    short = Conversation.where(id: conversation_of(100))
    long = Conversation.where(id: conversation_of(1_000))

    calls = priced { [short, long].each { |rows| described_class.new(account, sample: Crm::Ai::ReadingSample.new(rows)).payload(1) } }

    # 900 characters in Portuguese more, at 3 a token (2 with a model of Anthropic).
    expect(calls.second.first - calls.first.first).to eq(300)
    create(:crm_ai_agent, account: account)
    allow(Crm::Ai::AccountProvider).to receive(:without_agent).and_return(instance_double(Crm::Ai::AccountProvider, provider: 'anthropic',
                                                                                                                    model: 'x'))
    calls = priced { [short, long].each { |rows| described_class.new(account, sample: Crm::Ai::ReadingSample.new(rows)).payload(1) } }
    expect(calls.second.first - calls.first.first).to eq(450)
  end

  it 'counts the titles the reading itself adds to the next calls' do
    conversation_of(100)

    calls = priced { [1, 2_000].each { |count| described_class.new(account, sample: sample).payload(count) } }

    expect(calls.second.first - calls.first.first).to be_between(2_000, 3_550)
  end

  it 'adds the rating only for the conversations where the customer wrote' do
    CrmAiAuditSetting.for!(account).update!(enabled: true)
    conversation_of(100)
    learning = priced { described_class.new(account, only: 'learn', sample: sample).payload(1) }.sole
    rated = priced { expect(described_class.new(account, sample: sample).payload(1)).to include(audits: true) }.sole
    expect(rated.second - learning.second).to eq(Crm::Ai::ReadingTokens::RATING_OUTPUT)

    account.messages.incoming.update_all(message_type: :outgoing) # rubocop:disable Rails/SkipsModelValidations
    learning = priced { described_class.new(account, only: 'learn', sample: sample).payload(1) }.sole
    expect(priced { described_class.new(account, sample: sample).payload(1) }.sole).to eq(learning)
  end

  it 'costs only the rating when the reading only rates' do
    CrmAiAuditSetting.for!(account).update!(enabled: true)
    conversation_of(100)

    calls = priced { %w[evaluate learn].each { |only| described_class.new(account, only: only, sample: sample).payload(1) } }

    expect(calls.first.second).to eq(Crm::Ai::ReadingTokens::RATING_OUTPUT)
    expect(calls.second.second).to eq(Crm::Ai::ReadingTokens::LEARNING_OUTPUT[true])
  end

  it 'asks for a confirmation above the amount the account chose or above what is left of the monthly limit' do
    allow(Crm::Ai::Pricing).to receive(:cost_cents).and_return(2)

    expect(described_class.new(account).payload(51)).to include(total_cents: 102.0, needs_confirmation: true, over_budget: false)

    setting.update!(self_learning_confirm_cents: 1_000, monthly_budget_cents: 50)
    expect(described_class.new(account).payload(30)).to include(needs_confirmation: true, over_budget: true)
  end

  it 'has no remaining amount when the account has no monthly limit' do
    setting.update!(monthly_budget_cents: nil)
    allow(Crm::Ai::Pricing).to receive(:cost_cents).and_return(1)

    expect(described_class.new(account).payload(10)).to include(remaining_cents: nil, needs_confirmation: false, over_budget: false)
  end
end
