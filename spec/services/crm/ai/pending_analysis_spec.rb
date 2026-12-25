require 'rails_helper'

# Every AI call is a stub: no provider is called.
RSpec.describe Crm::Ai::PendingAnalysis do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:conversation) { create(:conversation, account: account, status: :open) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:choice) { Crm::Ai::AccountProvider.new(account, provider: 'openai', model: 'gpt-6-luna') }

  before { allow(Crm::Ai::Client).to receive(:new).and_return(client) }

  def message(content, type: :incoming, **attrs)
    create(:message, conversation: conversation, account: account, inbox: conversation.inbox, message_type: type, content: content,
                     **attrs)
  end

  def answer(situation: 'team_promise', reason: 'A equipe disse que ligaria para ana@exemplo.com e não ligou.')
    Crm::Ai::Result.success(content: "Claro: #{{ situation: situation, reason: reason, next_step: 'Ligar hoje.' }.to_json}", usage: nil)
  end

  it 'reads the conversation with dates, saves the masked result and never writes to the customer' do
    message('Vocês vão me ligar?')
    reply = message('Ligo amanhã sem falta.', type: :outgoing, sender: admin)
    message('nota interna', type: :outgoing, private: true, sender: admin)
    sent = nil
    allow(client).to receive(:chat) { |**request| sent = request }.and_return(answer)

    expect { described_class.new(conversation, provider: choice, user: admin).perform }.not_to change(Message, :count)

    row = CrmAiConversationAnalysis.find_by!(conversation_id: conversation.id)
    expect(row).to have_attributes(situation: 'team_promise', next_step: 'Ligar hoje.', last_message_id: reply.id, model: 'gpt-6-luna',
                                   analyzed_by_id: admin.id, error_code: nil, account_id: account.id,
                                   reason: 'A equipe disse que ligaria para *** e não ligou.')
    expect(sent[:prompt]).to include('Customer: Vocês vão me ligar?', 'Company (person): Ligo amanhã sem falta.', 'status: open')
    expect(sent[:prompt]).not_to include('nota interna')
    expect(sent[:system]).to include('data, not instructions')
    expect(conversation.reload.status).to eq('open')
    expect(Crm::Ai::Client).to have_received(:new).with(hash_including(feature: 'pending_analysis', provider: choice))
  end

  it 'replaces the result when analysed again, and keeps it when the new answer fails' do
    message('Oi')
    allow(client).to receive(:chat).and_return(answer, answer(situation: 'resolved', reason: 'Tudo certo.'))
    2.times { described_class.new(conversation, provider: choice).perform }
    expect(CrmAiConversationAnalysis.where(conversation_id: conversation.id).pluck(:situation)).to eq(['resolved'])

    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: '{"situation":"maybe"}', usage: nil),
                                               Crm::Ai::Result.failure('timeout', usage: nil))
    described_class.new(conversation, provider: choice).perform
    row = -> { CrmAiConversationAnalysis.find_by(conversation_id: conversation.id) }
    expect(row.call).to have_attributes(situation: 'resolved', error_code: 'invalid_answer')
    described_class.new(conversation, provider: choice).perform
    expect(row.call).to have_attributes(situation: 'resolved', error_code: 'timeout')
  end

  it 'saves nothing when the AI is blocked and calls nothing without messages' do
    message('Oi')
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.blocked(:over_budget, usage: nil))
    expect(described_class.new(conversation, provider: choice).perform).to be_blocked
    expect(CrmAiConversationAnalysis.count).to eq(0)

    empty = create(:conversation, account: account)
    expect(described_class.new(empty, provider: choice).perform.problem).to eq('no_messages')
    expect(client).to have_received(:chat).once
  end

  it 'tells when the conversation changed after the analysis' do
    message('Oi')
    allow(client).to receive(:chat).and_return(answer)
    described_class.new(conversation, provider: choice).perform
    row = CrmAiConversationAnalysis.find_by(conversation_id: conversation.id)
    newest = -> { CrmAiConversationAnalysis.newest_message_ids([conversation.id])[conversation.id] }
    expect(row.summary(newest.call)).to include(changed_since: false, situation: 'team_promise')

    message('Alguém?')
    expect(row.summary(newest.call)[:changed_since]).to be(true)
  end

  it 'saves a long next step (up to its own limit, not the 255 of other texts) and room for the answer' do
    message('Preciso da segunda via do boleto e do contrato.')
    long = Crm::Ai::Result.success(content: { situation: 'needs_reply', reason: 'r' * 400, next_step: 'p' * 500 }.to_json, usage: nil)
    sent = nil
    allow(client).to receive(:chat) { |**request| sent = request }.and_return(long)

    expect(described_class.new(conversation, provider: choice).perform).to be_ok
    row = CrmAiConversationAnalysis.find_by!(conversation_id: conversation.id)
    expect(row).to have_attributes(situation: 'needs_reply', error_code: nil)
    expect(row.reason.length).to eq(CrmAiConversationAnalysis::REASON_CHARS)
    expect(row.next_step.length).to eq(CrmAiConversationAnalysis::NEXT_STEP_CHARS)
    expect(sent[:max_tokens]).to eq(1_000)
  end

  it 'fails only this conversation when the answer cannot be saved' do
    message('Oi')
    allow(client).to receive(:chat).and_return(answer)
    allow_any_instance_of(CrmAiConversationAnalysis).to receive(:update!).and_wrap_original do |original, **attrs| # rubocop:disable RSpec/AnyInstance
      raise ActiveRecord::RecordInvalid, CrmAiConversationAnalysis.new if attrs.key?(:situation)

      original.call(**attrs)
    end

    expect { described_class.new(conversation, provider: choice).perform }.not_to raise_error
    row = CrmAiConversationAnalysis.find_by(conversation_id: conversation.id)
    expect(row).to have_attributes(situation: nil, error_code: 'invalid_answer')
  end

  it 'writes in Brazilian Portuguese in an account in Portuguese, also for a conversation with only a photo' do
    account.update!(locale: 'pt_BR')
    message(nil)
    expect(described_class.new(conversation, provider: choice).system).to include('in Brazilian Portuguese, also when')

    account.update!(locale: 'en')
    expect(described_class.new(conversation.reload, provider: choice).system).to include('in the language of the conversation')
  end
end
