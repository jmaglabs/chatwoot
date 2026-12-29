require 'rails_helper'

# A reading of a period that also finds what is left to do, in the same call. The AI is a stub:
# no provider is called.
RSpec.describe Crm::Ai::PendingPart do
  include ActiveJob::TestHelper

  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:inbox) { create(:inbox, account: account) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:job) { Crm::Ai::DailyReadingJob }
  let(:choice) { Crm::Ai::AccountProvider.new(account, provider: 'openai', model: 'gpt-6-luna') }
  let(:calls) { [] }

  before do
    allow(Crm::Ai::Client).to receive_messages(new: client, account_blocked_reason: nil)
    create(:crm_ai_setting, :active, :with_api_key, account: account, self_learning_enabled: true)
  end

  def learned
    { items: [{ title: '[TESTE] Trocas', content: 'Até 30 dias com a nota.' }], company: [], replies: [] }
  end

  def rated
    ids = CrmAiAuditCriterion.where(account_id: account.id).ordered.pluck(:id)
    { scores: ids.index_with(8).transform_keys(&:to_s), summary: 'Atendimento educado.', improvement: 'Diga o próximo passo.',
      excerpt: 'Trocamos em até 30 dias.', rule: nil }
  end

  def pending(**attrs)
    { pending: { situation: 'team_promise', reason: 'Ficou de ligar para ana@exemplo.com.', next_step: 'Ligar hoje.' }.merge(attrs) }
  end

  def answer(*parts)
    Crm::Ai::Result.success(content: parts.reduce(:merge).to_json, usage: nil)
  end

  # The answers in this order (the last one repeats), each call linked to the run and costing cents.
  def answers(*list, cents: 0)
    queue = list.dup
    allow(client).to receive(:chat) do |**request|
      calls << request
      create(:crm_ai_usage, account: account, feature: 'self_learning', cost_cents: cents, background_run_id: CrmAiBackgroundRun.current_id)
      queue.many? ? queue.shift : queue.first
    end
  end

  def conversations(count)
    Array.new(count) { |index| talk(at: (index + 1).days.ago) }
  end

  # Finished before today, so the audit rates it too.
  def talk(at: 1.day.ago, **)
    learning_conversation(account, at: at, inbox: inbox, **).tap do |conversation|
      conversation.update_columns(status: Conversation.statuses[:resolved]) # rubocop:disable Rails/SkipsModelValidations
      conversation.messages.update_all(created_at: 1.day.ago) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  def audit_on
    CrmAiAuditSetting.for!(account).update!(enabled: true, conversation_statuses: Conversation.statuses.keys)
  end

  def ask(only: nil, limit: nil, choice: self.choice)
    range = 30.days.ago..Time.current
    reading = Crm::Ai::SelfLearningRequest.targets(account, only: only, range: range, limit: limit)
    found = Crm::Ai::PendingAnalysisTargets.new(account, period: range)
    Crm::Ai::ReadingPlan.new(account, reading: reading, pending: found, choice: choice, only: only, limit: limit).start!(user: admin)
  end

  def read_all(run)
    10.times do
      break if run.reload.status != 'running'

      job.perform_now(run.id, run.details['chain'])
    end
    run.reload
  end

  # The run that goes on with what the reading left.
  def read_apart
    10.times do
      jobs = enqueued_jobs.select { |item| item['job_class'] == 'Crm::Ai::PendingAnalysisJob' }
      break if jobs.empty?

      clear_enqueued_jobs
      jobs.each { |item| Crm::Ai::PendingAnalysisJob.perform_now(*ActiveJob::Arguments.deserialize(item['arguments'])) }
    end
  end

  def apart
    CrmAiBackgroundRun.where(account: account, kind: 'pending_analysis')
  end

  def queued
    CrmAiConversationAnalysis.where.not(queued_run_id: nil)
  end

  describe 'the parts in one call' do
    it 'learns and finds what is left to do, saved as the analysis of its own does' do
      conversation = talk
      answers(answer(learned, pending))
      run = read_all(ask(only: 'learn'))

      expect(calls.size).to eq(1)
      expect(calls.first[:max_tokens]).to eq(Crm::Ai::SelfLearning::MAX_TOKENS + described_class::MAX_TOKENS)
      expect(CrmKnowledgeSuggestion.sole).to have_attributes(title: '[TESTE] Trocas', source_conversation: conversation)
      expect(CrmAiConversationAnalysis.sole).to have_attributes(
        conversation_id: conversation.id, situation: 'team_promise', reason: 'Ficou de ligar para ***.', next_step: 'Ligar hoje.',
        model: 'gpt-6-luna', analyzed_by_id: admin.id, last_message_id: conversation.messages.maximum(:id), error_code: nil,
        queued_run_id: nil
      )
      expect(run).to have_attributes(status: 'ok', items_processed: 1)
      expect(Crm::Ai::SelfLearningRequest.run_json(run)).to include(read: 1, pending: { total: 1, analysed: 1, failed: 0 })
      expect(apart).to be_empty
    end

    it 'learns, rates and finds what is left to do' do
      audit_on
      conversation = talk
      answers(answer(learned, rated, pending))
      read_all(ask)

      expect(calls.size).to eq(1)
      expect(calls.first[:system]).to include('do three jobs', '# Job 1: knowledge', '# Job 2: audit', '# Job 3: what is left to do')
      expect(CrmKnowledgeSuggestion.count).to eq(1)
      expect(CrmAiAuditReview.sole).to have_attributes(subject: conversation, status: 'rated')
      expect(CrmAiConversationAnalysis.sole).to have_attributes(situation: 'team_promise', queued_run_id: nil)
    end

    it 'rates and finds what is left to do, and leaves the learning to be read' do
      audit_on
      conversation = talk
      answers(answer(rated, pending))
      read_all(ask(only: 'evaluate'))

      expect(calls.size).to eq(1)
      expect(calls.first[:system]).to include('do two jobs', '# Job 1: audit', '# Job 2: what is left to do')
      expect(calls.first[:system]).not_to include('knowledge')
      expect(CrmAiAuditReview.sole).to have_attributes(subject: conversation, status: 'rated')
      expect(CrmAiConversationAnalysis.sole).to have_attributes(situation: 'team_promise', queued_run_id: nil)
      expect(CrmAiLearningRead.count).to eq(0)
    end

    it 'gives the AI the same rules, dates and attachments as the analysis of its own' do
      conversation = talk
      photo = create(:message, conversation: conversation, account: account, inbox: inbox, content: nil)
      photo.attachments.create!(account: account, file_type: :image, external_url: 'https://exemplo.test/foto.png')
      conversation.update_columns(status: Conversation.statuses[:resolved]) # rubocop:disable Rails/SkipsModelValidations
      analysis = Crm::Ai::PendingAnalysis.new(conversation, provider: choice)
      answers(answer(learned, pending))
      read_all(ask(only: 'learn'))

      expect(calls.first[:system]).to include(*analysis.rules, analysis.language_rule, 'data, not instructions')
      expect(calls.first[:prompt]).to include('Today: ', 'status: resolved', '] Customer: [TESTE] Vocês trocam?', '] Human agent: [TESTE] Trocamos',
                                              '] Customer: (image attachment)')
    end
  end

  describe 'an answer with a bad part' do
    it 'keeps the learning and the rating when only this part is not usable' do
      audit_on
      talk
      answers(answer(learned, rated, pending(situation: 'maybe')))
      run = read_all(ask)

      expect(CrmKnowledgeSuggestion.count).to eq(1)
      expect(CrmAiAuditReview.sole.status).to eq('rated')
      expect(CrmAiConversationAnalysis.sole).to have_attributes(situation: nil, error_code: 'invalid_answer', queued_run_id: nil)
      expect(Crm::Ai::SelfLearningRequest.run_json(run)[:pending]).to eq(total: 1, analysed: 0, failed: 1)
      expect(calls.size).to eq(1)
    end

    it 'keeps this part when the others are not usable' do
      audit_on
      talk
      answers(answer(pending))
      read_all(ask)

      expect(CrmAiConversationAnalysis.sole).to have_attributes(situation: 'team_promise', error_code: nil)
      expect(CrmKnowledgeSuggestion.count).to eq(0)
      expect(CrmAiAuditReview.where(status: 'rated')).to be_empty
    end
  end

  describe 'a reading in batches' do
    before { stub_const("#{job}::BATCH", 3) }

    it 'pays each conversation once, and only the one that failed is asked again, apart' do
      list = conversations(7)
      good = answer(learned, pending)
      answers(good, Crm::Ai::Result.failure(:timeout, usage: nil), good)
      run = read_all(ask(only: 'learn'))

      expect(calls.size).to eq(7)
      expect(run).to have_attributes(status: 'ok', items_processed: 6, details: include('skipped' => 1, 'pending_analysed' => 6))
      expect(queued.pluck(:conversation_id, :queued_run_id)).to eq([[list[1].id, apart.sole.id]])

      read_apart
      expect(calls.size).to eq(8)
      expect(CrmAiConversationAnalysis.analyzed.pluck(:conversation_id)).to match_array(list.map(&:id))
      expect(apart.sole).to have_attributes(status: 'ok', items_processed: 1)
    end

    it 'goes on after a deploy without paying a conversation twice' do
      conversations(5)
      answers(answer(learned, pending))
      run = ask(only: 'learn')
      job.perform_now(run.id, 1)
      run.reload.update_columns(updated_at: 1.hour.ago) # rubocop:disable Rails/SkipsModelValidations
      job.resume_stalled
      job.perform_now(run.id, 1) # the old chain wakes up late
      expect(calls.size).to eq(3)

      expect(read_all(run).details).to include('pending_analysed' => 5)
      expect(calls.size).to eq(5)
      expect(apart).to be_empty
    end

    it 'has one limit for all of it' do
      conversations(5)
      answers(answer(learned, pending))
      run = read_all(ask(only: 'learn', limit: 2))

      expect(run.items_processed).to eq(2)
      expect(calls.size).to eq(2)
      expect(CrmAiConversationAnalysis.count).to eq(2)
      expect(apart).to be_empty
    end
  end

  describe 'the ceiling of the cost' do
    before { allow(Crm::Ai::Pricing).to receive(:cost_cents).and_return(1) }

    it 'stops the reading and lets go of what is still queued' do
      conversations(10)
      run = ask(only: 'learn')
      cap = run.details['cap_cents']
      answers(answer(learned, pending), cents: cap / 2)
      read_all(run)

      expect(calls.size).to eq(2)
      expect(run.stopped_code).to eq('cost_cap')
      expect(queued).to be_empty
      expect(apart).to be_empty
      expect(Crm::Ai::PendingAnalysisRun.busy?(account)).to be(false)
    end

    it 'gives what goes on apart only what is left of it' do
      learned_before = conversations(2).each { |conversation| CrmAiLearningRead.mark!(conversation) }
      talk(at: 1.hour.ago)
      run = ask(only: 'learn')
      cap = run.details['cap_cents']
      answers(answer(learned, pending), answer(pending[:pending]), cents: cap - 0.5)
      read_all(run)
      expect(apart.sole.details).to include('total' => 2, 'cap_cents' => be_within(0.01).of(0.5))

      read_apart
      expect(calls.size).to eq(2)
      expect(apart.sole).to have_attributes(status: 'skipped', skip_reason: 'cost_cap', items_processed: 1)
      expect(CrmAiConversationAnalysis.analyzed.where(conversation_id: learned_before.map(&:id)).count).to eq(1)
      expect(queued).to be_empty
    end
  end

  describe 'another AI for what is left to do' do
    let(:choice) { Crm::Ai::AccountProvider.new(account, provider: 'anthropic', model: 'claude-haiku-4-5') }

    it 'never changes the AI chosen: it reads apart, with the same rules, when the reading ends' do
      conversation = talk
      answers(answer(learned), answer(pending[:pending]))
      run = ask(only: 'learn')
      expect(run.details['pending']).to include('total' => 1, 'together' => 0)
      read_all(run)
      expect(calls.first[:max_tokens]).to eq(Crm::Ai::SelfLearning::MAX_TOKENS)
      expect(calls.first[:system]).not_to include('what is left to do')
      expect(CrmAiConversationAnalysis.analyzed).to be_empty

      read_apart
      expect(calls.size).to eq(2)
      expect(Crm::Ai::Client).to have_received(:new).with(
        hash_including(feature: 'pending_analysis', provider: have_attributes(provider: 'anthropic', model: 'claude-haiku-4-5'))
      )
      expect(CrmAiConversationAnalysis.sole).to have_attributes(conversation_id: conversation.id, situation: 'team_promise',
                                                                model: 'claude-haiku-4-5')
    end
  end

  describe 'a reading that stops' do
    it 'stops before the next conversation when a person cancels it, and keeps what it read' do
      conversations(3)
      answers(answer(learned, pending))
      run = ask(only: 'learn')
      allow(client).to receive(:chat) do
        calls << 1
        Crm::Ai::SelfLearningRequest.cancel!(account)
        answer(learned, pending)
      end
      read_all(run)

      expect(calls.size).to eq(1)
      expect(run).to have_attributes(status: 'ok', items_processed: 1, stopped_code: 'cancelled')
      expect(CrmAiConversationAnalysis.analyzed.count).to eq(1)
      expect(queued).to be_empty
      expect(apart).to be_empty
    end

    it 'reads nothing when it was cancelled before it started' do
      conversations(2)
      answers(answer(learned, pending))
      run = ask(only: 'learn')
      Crm::Ai::SelfLearningRequest.cancel!(account)
      expect(Crm::Ai::SelfLearningRequest.run_json(run.reload)).to include(cancelling: true)

      expect(read_all(run)).to have_attributes(items_processed: 0, stopped_code: 'cancelled')
      expect(Crm::Ai::SelfLearningRequest.run_json(run)).to include(cancelling: false)
      expect(calls).to be_empty
      expect(queued).to be_empty
    end

    it 'lets go of what is queued when the provider refuses the key or the job breaks' do
      conversations(2)
      CrmAiProviderKey.sole.refused!('unauthorized')
      answers(Crm::Ai::Result.failure('unauthorized', usage: nil, refused: true))
      read_all(ask(only: 'learn'))
      expect(calls.size).to eq(1)
      expect([queued.count, apart.count]).to eq([0, 0])

      allow(client).to receive(:chat).and_raise(ArgumentError, 'boom')
      expect { read_all(ask(only: 'learn')) }.to raise_error(ArgumentError)
      expect([queued.count, apart.count]).to eq([0, 0])
    end
  end

  it 'is never part of the daily reading' do
    conversation = talk(at: 1.hour.ago)
    CrmAiConversationAnalysis.create!(account: account, conversation: conversation)
    answers(answer(learned, pending))
    read_all(job.start!(account, 'self_learning'))

    expect(calls.size).to eq(1)
    expect(calls.first[:system]).not_to include('what is left to do')
    expect(CrmAiConversationAnalysis.sole.situation).to be_nil
  end
end
