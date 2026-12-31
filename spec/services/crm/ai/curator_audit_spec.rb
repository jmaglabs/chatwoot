require 'rails_helper'

# The Curador e Auditor reads each conversation once for both of its parts:
# Aprender (Crm::Ai::SelfLearning) and Avaliar (Crm::Ai::DailyAudit), whichever
# reads first. Every AI call is a stub: no provider is called.
RSpec.describe 'Curador e Auditor: one reading for both parts' do # rubocop:disable RSpec/DescribeClass
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:zone) { Time.find_zone('America/Sao_Paulo') }
  let(:day) { Date.new(2026, 12, 16) }
  let(:now) { zone.local(2026, 12, 17, 7, 10) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:attendant) { create(:user, account: account, role: :agent) }
  let!(:settings) { create(:crm_ai_setting, :active, account: account, self_learning_enabled: true) }
  let!(:audit) { CrmAiAuditSetting.for!(account).tap { |row| row.update!(enabled: true) } }
  let(:criteria) { CrmAiAuditCriterion.where(account_id: account.id).ordered.to_a }

  before do
    allow(Crm::Ai::Client).to receive_messages(new: client, account_blocked_reason: nil)
  end

  # The flat JSON of both parts: one article to learn and the rating.
  def answer(title: 'Trocas', **texts)
    scores = { criteria[0].id.to_s => 8, criteria[1].id.to_s => 6, criteria[2].id.to_s => true, criteria[3].id.to_s => nil,
               criteria[4].id.to_s => false }
    Crm::Ai::Result.success(content: { items: [{ title: title, content: 'Até 30 dias com a nota fiscal.' }], company: [],
                                       scores: scores, summary: 'Atendimento educado.',
                                       improvement: 'Diga o próximo passo.', excerpt: 'Trocamos em até 30 dias.', rule: nil,
                                       **texts }.to_json,
                            usage: nil)
  end

  # A resolved conversation answered by a person on the day.
  def answered_conversation
    conversation = create(:conversation, account: account)
    at = zone.local(day.year, day.month, day.day, 14)
    create(:message, conversation: conversation, account: account, inbox: conversation.inbox, content: '[TESTE] Vocês trocam?',
                     created_at: at)
    create(:message, conversation: conversation, account: account, inbox: conversation.inbox, message_type: :outgoing,
                     sender: attendant, content: '[TESTE] Trocamos em até 30 dias.', created_at: at + 1.minute)
    conversation.update_columns(status: Conversation.statuses[:resolved], updated_at: now - 2.hours) # rubocop:disable Rails/SkipsModelValidations
    conversation
  end

  it 'rates in the same call when the Curador reads first, and the audit does not read it again' do
    conversation = answered_conversation
    allow(client).to receive(:chat).and_return(answer)

    expect(Crm::Ai::SelfLearning.new(account, now: now).perform).to eq(1)

    expect(client).to have_received(:chat).once
    expect(client).to have_received(:chat).with(hash_including(system: include('# Job 1: knowledge', '"replies"', '# Job 2: audit'),
                                                               prompt: include('Human agent: [TESTE] Trocamos'),
                                                               max_tokens: Crm::Ai::CuratorAuditPrompt::MAX_TOKENS))
    expect(CrmKnowledgeSuggestion.sole).to have_attributes(title: 'Trocas', status: 'pending', source_conversation: conversation)
    expect(CrmAiAuditReview.sole).to have_attributes(subject: conversation, report_date: day, status: 'rated', handled_by: 'human',
                                                     agent_id: attendant.id)

    expect(Crm::Ai::DailyAudit.new(account, date: day, now: now).perform).to eq(0)
    expect(client).to have_received(:chat).once
  end

  it 'learns in the same call when the audit reads first, and the Curador does not read it again' do
    conversation = answered_conversation
    allow(client).to receive(:chat).and_return(answer)
    run = CrmAiBackgroundRun.new(account: account, kind: 'daily_audit', started_at: now)

    expect(Crm::Ai::DailyAudit.new(account, date: day, now: now).perform(run: run)).to eq(1)

    expect(client).to have_received(:chat).with(hash_including(system: include('# Job 1: knowledge', '# Job 2: audit'))).once
    expect(CrmAiAuditReview.sole).to have_attributes(subject: conversation, status: 'rated')
    expect(CrmKnowledgeSuggestion.sole).to have_attributes(title: 'Trocas', status: 'pending', source_conversation: conversation)
    expect(run.items_created).to eq(1)

    expect(Crm::Ai::SelfLearning.new(account, now: now).perform).to eq(0)
    expect(client).to have_received(:chat).once
  end

  it 'reads a conversation of only the company to learn, without asking for a rating' do
    conversation = answered_conversation
    conversation.messages.incoming.delete_all
    allow(client).to receive(:chat).and_return(answer)
    run = CrmAiBackgroundRun.new(account: account, kind: 'self_learning', started_at: now)

    expect(Crm::Ai::SelfLearning.new(account, now: now).perform(run: run)).to eq(1)

    expect(client).to have_received(:chat).with(hash_including(system: satisfy { |text| text.exclude?('# Job 2') },
                                                               max_tokens: Crm::Ai::SelfLearning::MAX_TOKENS)).once
    expect(CrmAiAuditReview.sole).to have_attributes(subject: conversation, report_date: day, status: 'no_customer', score: nil)
    expect(run.details).to include('no_customer' => 1, 'knowledge' => 1)
    expect(run.details).not_to include('errors')

    expect(Crm::Ai::DailyAudit.new(account, date: day, now: now).perform).to eq(0)
    expect(client).to have_received(:chat).once
  end

  it 'gives an answer of both parts room to end' do
    answered_conversation
    limit = Crm::Ai::CuratorAuditPrompt::MAX_TOKENS
    usage = create(:crm_ai_usage, account: account, feature: 'self_learning', output_tokens: limit)
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: '{"items": [], "scores": {"1"', usage: usage))
    run = CrmAiBackgroundRun.new(account: account, kind: 'self_learning', started_at: now)

    Crm::Ai::SelfLearning.new(account, now: now).perform(run: run)

    expect(limit).to be > 1_350 # where answers were cut on 26/12/2026
    expect(run.details['error_reasons']).to eq('truncated' => 1)
  end

  it 'never asks for notes about the contact nor saves them, whichever part reads first' do
    allow(client).to receive(:chat) { answer(title: SecureRandom.hex(4), memories: [{ content: 'Prefere falar depois das 18h.' }]) }

    [Crm::Ai::SelfLearning.new(account, now: now), Crm::Ai::DailyAudit.new(account, date: day, now: now)].each do |reader|
      create(:crm_contact_memory, account: account, contact: answered_conversation.contact, content: 'Cliente desde 2022.')
      reader.perform
    end

    expect(client).to have_received(:chat).with(hash_including(system: satisfy { |text| !text.match?(/memories|Cliente desde 2022/) })).twice
    expect(CrmKnowledgeSuggestion.pluck(:kind)).to eq(%w[knowledge knowledge])
  end

  # What a person asked for in Analisar período, read in batches as Sidekiq would.
  describe 'a period asked for only one part' do
    let(:request) { Crm::Ai::SelfLearningRequest }

    before { travel_to(now) }

    def targets(only, **)
      request.targets(account, only: only, range: Range.new(nil, now), **)
    end

    def read_period(only, limit: nil)
      run = request.start!(account, targets(only, limit: limit), only: only)
      20.times { run.reload.status == 'running' && Crm::Ai::DailyReadingJob.perform_now(run.id, run.details['chain']) }
      run.reload
    end

    it 'only learns, even with the audit on, and leaves the rating to be done' do
      answered_conversation
      allow(client).to receive(:chat).and_return(answer)

      expect(read_period('learn')).to have_attributes(status: 'ok', items_processed: 1, items_created: 1)
      expect(client).to have_received(:chat).with(hash_including(system: satisfy { |text| text.exclude?('# Job 2: audit') })).once
      expect(CrmAiAuditReview.count).to eq(0)
      expect(targets('evaluate').count).to eq(1)
    end

    it 'only rates, in the call of the daily audit, and leaves the conversation to be learned' do
      conversation = answered_conversation
      allow(client).to receive(:chat).and_return(answer)
      settings.update!(self_learning_enabled: false)

      run = read_period('evaluate')

      expect(run).to have_attributes(status: 'ok', items_processed: 1, items_created: 0, rated_count: 1)
      expect(client).to have_received(:chat).with(hash_including(system: satisfy { |text| text.exclude?('# Job 1') },
                                                                 max_tokens: Crm::Ai::DailyAudit::MAX_TOKENS)).once
      expect(Crm::Ai::Client).to have_received(:new).with(hash_including(feature: 'daily_audit'))
      expect(CrmAiAuditReview.sole).to have_attributes(subject: conversation, report_date: day, status: 'rated', agent_id: attendant.id)
      expect(CrmKnowledgeSuggestion.count).to eq(0)
      expect(targets('evaluate').count).to eq(0)
      expect(targets('learn').count).to eq(1)
    end

    it 'tries each conversation once in several batches, with failures in the middle, up to the limit' do
      ids = Array.new(14) { answered_conversation.id }
      tried = []
      allow(Crm::Ai::Client).to receive(:new) do |conversation:, **|
        tried << conversation.id
        client
      end
      failed = Crm::Ai::Result.failure('timeout', usage: nil)
      allow(client).to receive(:chat) { [3, 11].include?(tried.size) ? failed : answer }

      run = read_period('evaluate', limit: 13)

      expect(tried.size).to eq(13)
      expect(tried.uniq.size).to eq(13)
      expect(ids).to include(*tried)
      expect(run).to have_attributes(status: 'ok', items_processed: 11)
      expect(run.details).to include('skipped' => 2, 'requested' => 13)
      # The one not reached, and the two the AI did not answer: a new request may rate them.
      expect(targets('evaluate').count).to eq(3)
    end

    it 'leaves out of a reading that only rates the conversations where the customer never wrote' do
      silent = answered_conversation
      silent.messages.incoming.delete_all
      talked = answered_conversation
      allow(client).to receive(:chat).and_return(answer)

      expect(targets('evaluate')).to have_attributes(count: 1, no_customer: 1)
      expect(targets('learn')).to have_attributes(count: 2, no_customer: 1)
      expect(read_period('evaluate')).to have_attributes(status: 'ok', items_processed: 1)
      expect(client).to have_received(:chat).once
      expect(CrmAiAuditReview.sole.subject).to eq(talked)
    end

    it 'reads each one once with both parts, in batches, though some get no rating' do
      silent = Array.new(12) { answered_conversation }.each_slice(2).map(&:first)
      silent.each { |conversation| conversation.messages.incoming.delete_all }
      allow(client).to receive(:chat).and_return(answer)

      run = read_period(nil)

      expect(client).to have_received(:chat).exactly(12).times
      expect(run).to have_attributes(status: 'ok', items_processed: 12, rated_count: 6, details: include('no_customer' => 6))
      expect(CrmAiAuditReview.where(subject: silent).pluck(:status).uniq).to eq(['no_customer'])
    end

    it 'stops at the first call the provider refuses, without marking the conversation' do
      2.times { answered_conversation }
      allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('unauthorized', usage: nil, refused: true))

      expect(read_period('evaluate').stopped_code).to eq('unauthorized')
      expect(client).to have_received(:chat).once
      expect(CrmAiAuditReview.count).to eq(0)
    end

    it 'rates only the inboxes and the people or AI the audit follows, on the day of the last reply' do
      conversation = answered_conversation
      today = answered_conversation
      today.messages.update_all(created_at: now - 1.hour) # rubocop:disable Rails/SkipsModelValidations

      expect(targets('evaluate').batch(10)).to eq([conversation])
      expect(targets('evaluate', inbox_id: [today.inbox_id]).count).to eq(0)
      audit.update!(audience: 'ai')
      expect(targets('evaluate').count).to eq(0)
      audit.update!(audience: 'both', inbox_ids: [today.inbox_id])
      expect(targets('evaluate').count).to eq(0)
    end
  end

  it 'only learns when Avaliar is off or has no criteria' do
    answered_conversation
    audit.update!(enabled: false)
    allow(client).to receive(:chat).and_return(answer)

    Crm::Ai::SelfLearning.new(account, now: now).perform

    expect(client).to have_received(:chat).with(hash_including(system: satisfy { |text| text.exclude?('# Job 2') },
                                                               prompt: include('Human agent: [TESTE] Trocamos'),
                                                               max_tokens: Crm::Ai::SelfLearning::MAX_TOKENS))
    expect(CrmAiAuditReview.count).to eq(0)
  end

  it 'only rates when Aprender is off or reads only on demand' do
    answered_conversation
    settings.update!(self_learning_schedule: 'on_demand')
    allow(client).to receive(:chat).and_return(answer)

    expect(Crm::Ai::DailyAudit.new(account, date: day, now: now).perform).to eq(1)

    expect(client).to have_received(:chat).with(hash_including(system: satisfy { |text| text.exclude?('# Job 1') },
                                                               max_tokens: Crm::Ai::DailyAudit::MAX_TOKENS))
    expect(CrmKnowledgeSuggestion.count).to eq(0)
    expect(CrmAiLearningRead.count).to eq(0)
  end

  it 'leaves today to the daily audit and follows its inboxes' do
    conversation = answered_conversation
    other_inbox = create(:inbox, account: account)
    audit.update!(inbox_ids: [other_inbox.id])
    allow(client).to receive(:chat).and_return(answer)

    Crm::Ai::SelfLearning.new(account, now: now).perform

    expect(client).to have_received(:chat).with(hash_including(system: satisfy { |text| text.exclude?('# Job 2') }))
    expect(CrmAiAuditReview.count).to eq(0)
    expect(Crm::Ai::AuditPart.new(account, now: now).for(conversation)).to be_nil
  end

  it 'rates only a day before today, leaving today to the daily audit' do
    conversation = answered_conversation
    later = now + 1.day
    allow(client).to receive(:chat).and_return(answer)
    conversation.messages.update_all(created_at: later - 1.hour) # rubocop:disable Rails/SkipsModelValidations

    expect(Crm::Ai::AuditPart.new(account, now: later).for(conversation)).to be_nil
    expect(Crm::Ai::AuditPart.new(account, now: later + 1.day).for(conversation)).to have_attributes(date: later.to_date)
  end

  it 'adds the instructions of each part to its own job' do
    answered_conversation
    CrmAiTeamAgent.for(account, CrmAiTeamAgent::CURATOR).update!(custom_instructions: 'Aprenda os preços.')
    CrmAiTeamAgent.for(account, CrmAiTeamAgent::AUDITOR).update!(custom_instructions: 'Cite o protocolo.')
    allow(client).to receive(:chat).and_return(answer)

    Crm::Ai::SelfLearning.new(account, now: now).perform

    expect(client).to have_received(:chat) do |options|
      learn, rate = options[:system].split('# Job 2: audit')
      expect(learn).to include('Aprenda os preços.')
      expect(rate).to include('Cite o protocolo.')
    end
  end

  # The longest texts the prompt asks for, all but the excerpt over 255 characters.
  it 'saves the rating with every text at the limit of the prompt, whichever part reads first' do
    texts = { summary: 'r' * Crm::Ai::AuditPrompt::SUMMARY_CHARS, improvement: 'm' * Crm::Ai::AuditPrompt::IMPROVEMENT_CHARS,
              excerpt: 't' * Crm::Ai::AuditPrompt::EXCERPT_CHARS }
    allow(client).to receive(:chat).and_return(answer(**texts))
    learned = answered_conversation
    Crm::Ai::SelfLearning.new(account, now: now).perform
    rated = answered_conversation
    Crm::Ai::DailyAudit.new(account, date: day, now: now).perform

    expect(CrmAiAuditReview.order(:id).map(&:subject)).to eq([learned, rated])
    expect(CrmAiAuditReview.all).to all(have_attributes(status: 'rated', **texts))
  end

  # Five conversations in batches of two; what the AI answered for the second and
  # the fourth is longer than the columns, so their texts cannot be saved.
  describe 'a conversation that cannot be saved' do
    include ActiveJob::TestHelper

    let!(:conversations) { Array.new(5) { answered_conversation } }

    before do
      account.enable_features!('ai_agents')
      stub_const('Crm::Ai::DailyReadingJob::BATCH', 2)
      stub_const('Crm::Ai::AuditPrompt::IMPROVEMENT_CHARS', 600)
      stub_const('Crm::Ai::SelfLearning::TITLE_CHARS', 200)
      answers = [answer(title: 'A'), answer(title: 'B', improvement: 'm' * 501), answer(title: 'C'), answer(title: 'd' * 151),
                 answer(title: 'E')]
      allow(client).to receive(:chat).and_return(*answers)
    end

    # Reads the whole round of the date, batch after batch.
    def read_round(date)
      travel_to(now) do
        perform_enqueued_jobs { Crm::Ai::DailyReadingJob.start!(account, 'daily_audit', date: date) }
      end
      CrmAiBackgroundRun.sole
    end

    def expect_whole_round_read(run)
      expect(client).to have_received(:chat).exactly(5).times
      expect(run).to have_attributes(items_processed: 5, error_code: nil, finished_at: be_present)
      expect(run.status).not_to eq('error')
      expect(run.details).to include('conversations' => 4, 'knowledge' => 4, 'errors' => 2)
    end

    # Everything the good conversations gave was saved; the bad ones count as read.
    def expect_the_others_saved
      expect(CrmAiAuditReview.order(:subject_id).pluck(:subject_id, :status)).to eq(
        conversations.map(&:id).zip(%w[rated error rated rated rated])
      )
      expect(CrmKnowledgeSuggestion.order(:id).pluck(:title)).to eq(%w[A B C E])
      expect(CrmAiLearningRead.pluck(:conversation_id)).to match_array(conversations.map(&:id))
    end

    it 'does not stop the reading of the Curador and is not read again' do
      expect_whole_round_read(read_round(now.to_date))
      expect_the_others_saved
      expect(settings.reload.self_learning_checked_until).to eq(now)
    end

    it 'does not stop the rating of the day and is not read again' do
      expect_whole_round_read(read_round(day))
      expect_the_others_saved
    end
  end
end
