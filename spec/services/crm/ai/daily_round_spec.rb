require 'rails_helper'

# The daily round of an account with Avaliar on: one reading, one limit, for
# rating and learning. Every AI call is a stub: no provider is called.
RSpec.describe Crm::Ai::DailyRound do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:zone) { Time.find_zone('America/Sao_Paulo') }
  let(:day) { Date.new(2026, 12, 16) }
  let(:now) { zone.local(2026, 12, 16, 23, 0) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:attendant) { create(:user, account: account, role: :agent) }
  let(:rated_inbox) { create(:inbox, account: account) }
  let!(:settings) { create(:crm_ai_setting, :active, account: account, self_learning_enabled: true, self_learning_daily_limit: nil) }
  let!(:audit) { CrmAiAuditSetting.for!(account).tap { |row| row.update!(enabled: true, inbox_ids: [rated_inbox.id]) } }
  let(:run) do
    CrmAiBackgroundRun.create!(account: account, kind: 'daily_audit', status: 'running', started_at: now,
                               details: { 'daily' => 1, 'date' => day.iso8601 })
  end
  let(:read_ids) { [] }

  before do
    travel_to now
    ids = read_ids
    allow(Crm::Ai::Client).to receive(:account_blocked_reason).and_return(nil)
    # Each call is recorded as the client does, linked to the run.
    allow(Crm::Ai::Client).to receive(:new) do |**args|
      ids << args[:conversation].id
      create(:crm_ai_usage, account: account, feature: args[:feature], conversation: args[:conversation], background_run_id: run.id)
      client
    end
    allow(client).to receive(:chat).and_return(answer)
  end

  def answer
    criteria = CrmAiAuditCriterion.where(account_id: account.id).ordered
    scores = criteria.to_h { |criterion| [criterion.id.to_s, criterion.scale == 'yes_no' ? true : 8] }
    Crm::Ai::Result.success(content: { items: [], company: [], scores: scores, summary: 'Bom.', improvement: 'Nada.',
                                       excerpt: 'Oi', rule: nil }.to_json, usage: nil)
  end

  def answered_conversation(inbox)
    conversation = create(:conversation, account: account, inbox: inbox)
    at = now - 5.hours
    create(:message, conversation: conversation, account: account, inbox: inbox, content: '[TESTE] Vocês trocam?', created_at: at)
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, sender: attendant,
                     content: '[TESTE] Sim.', created_at: at + 1.minute)
    conversation.update_columns(status: Conversation.statuses[:resolved], updated_at: now - 2.hours) # rubocop:disable Rails/SkipsModelValidations
    conversation
  end

  # The batches as the job runs them, each with a new round, with a ceiling against a loop.
  def read_day(batch: 10, ceiling: 8)
    (1..ceiling).find do
      round = described_class.new(account, date: day, now: now)
      round.perform(run: run, batch: batch)
      run.save!
      run.reload
      !round.more?
    end
  end

  it 'reads each conversation once: what it rates also learns, and then what is left to learn' do
    rated = Array.new(3) { answered_conversation(rated_inbox) }
    learned = Array.new(2) { answered_conversation(create(:inbox, account: account)) }

    expect(read_day(batch: 2)).to be_present

    expect(read_ids).to match_array((rated + learned).map(&:id))
    expect(CrmAiAuditReview.pluck(:subject_id)).to match_array(rated.map(&:id))
    expect(CrmAiLearningRead.pluck(:conversation_id)).to match_array((rated + learned).map(&:id))
    expect(run).to have_attributes(items_processed: 5, rated_count: 3, skip_reason: nil)
    expect(CrmAiBackgroundRun.count).to eq(1)
  end

  it 'has one limit for both parts, not one for each' do
    2.times { answered_conversation(rated_inbox) }
    3.times { answered_conversation(create(:inbox, account: account)) }
    settings.update!(self_learning_daily_limit: 3)

    read_day(batch: 2)

    expect(read_ids.size).to eq(3)
    expect(run).to have_attributes(items_processed: 3, rated_count: 2, details: include('stopped_daily_limit' => 1))
  end

  it 'does not learn after the limit was used to rate, and leaves the rest for the next day' do
    2.times { answered_conversation(rated_inbox) }
    left = answered_conversation(create(:inbox, account: account))
    settings.update!(self_learning_daily_limit: 2)

    read_day

    expect(read_ids).not_to include(left.id)
    expect(read_ids.size).to eq(2)
    expect(run.details).to include('stopped_daily_limit' => 1)
    expect(settings.reload.self_learning_checked_until).to be < left.updated_at
  end

  it 'only learns when Avaliar was turned off or has no criteria' do
    learned = answered_conversation(rated_inbox)
    CrmAiAuditCriterion.where(account_id: account.id).update_all(active: false) # rubocop:disable Rails/SkipsModelValidations

    expect(read_day).to eq(1)

    expect(read_ids).to eq([learned.id])
    expect(CrmAiAuditReview.count).to eq(0)
    expect(run).to have_attributes(items_processed: 1, rated_count: 0, skip_reason: nil)
  end

  it 'only rates when Aprender is off or waits for a request' do
    answered_conversation(create(:inbox, account: account))
    rated = answered_conversation(rated_inbox)
    settings.update!(self_learning_schedule: 'on_demand')

    expect(read_day).to eq(1)

    expect(read_ids).to eq([rated.id])
    expect(CrmAiLearningRead.count).to eq(0)
  end

  it 'reads for the account only with a saved audit turned on' do
    expect(described_class.reads?(account)).to be(true)
    audit.update!(enabled: false)
    expect(described_class.reads?(account)).to be(false)
    expect(described_class.reads?(create(:account))).to be(false)
  end

  describe 'a day the last round could not finish' do
    let(:yesterday) { day - 1.day }

    def last_round(**details)
      create(:crm_ai_background_run, account: account, kind: 'daily_audit', status: 'ok', started_at: now - 1.day,
                                     details: { 'daily' => 1, 'date' => yesterday.iso8601 }.merge(details.stringify_keys))
    end

    def days
      described_class.days(account, day)
    end

    it 'is rated by the next one, after its own day, for a week' do
      last_round(days: [yesterday.iso8601], days_left: [(day - 7.days).iso8601, (day - 8.days).iso8601], stopped: 1, stopped_payment_required: 1)

      expect(days).to eq([day, day - 7.days, yesterday].map(&:iso8601))
    end

    it 'is not left when the round ended, or was out of budget or turned off by an administrator' do
      expect(days).to eq([day.iso8601])
      run = last_round(days: [])
      expect(days).to eq([day.iso8601])
      described_class::FINAL.each do |reason|
        run.update!(details: { 'daily' => 1, 'days' => [yesterday.iso8601], reason => 1 })
        expect(days).to eq([day.iso8601])
      end
      # A round of the version before had no list of days.
      run.update!(details: { 'daily' => 1, 'date' => yesterday.iso8601, 'stopped_payment_required' => 1 })
      expect(days).to eq([day.iso8601])
    end

    it 'is not left when only the daily limit cut it, but the days from before still wait' do
      last_round(days: [yesterday.iso8601, (day - 2.days).iso8601], days_left: [(day - 3.days).iso8601], stopped_daily_limit: 1)

      expect(days).to eq([day, day - 3.days, day - 2.days].map(&:iso8601))
    end

    it 'is left when the key refused the recordings of its calls' do
      audit.update!(inbox_ids: [])
      conversation = answered_conversation(rated_inbox)
      call = WhatsappVoiceCall.create!(account: account, inbox: rated_inbox, conversation: conversation, agent: attendant, status: 'completed',
                                       provider_call_id: 'wacid.FICTICIO', created_at: now - 4.hours,
                                       details: { 'recording' => { 'status' => 'ready' } })
      call.recording.attach(io: file_fixture('audio/tone.ogg').open, filename: 'call.ogg', content_type: 'audio/ogg', identify: false)
      refused = Crm::Ai::Result.failure('auth_error', usage: nil, refused: true)
      allow(Crm::Ai::Transcriber).to receive(:new).and_return(instance_double(Crm::Ai::Transcriber, call: refused))

      read_day

      expect(CrmAiAuditReview.group(:channel, :status).count).to eq(%w[conversation rated] => 1, %w[call error] => 1)
      expect(described_class.days(account, day + 1.day)).to eq([day + 1.day, day].map(&:iso8601))
    end

    it 'is left when the AI was not answering as the daily limit came, below ten or in the middle' do
      conversations = Array.new(10) { answered_conversation(rated_inbox) }
      { 5 => 0, 8 => 3 }.each do |limit, answered|
        CrmAiAuditReview.delete_all
        CrmAiUsage.delete_all
        read_ids.clear
        run.update!(details: { 'daily' => 1, 'date' => day.iso8601, 'days' => [day.iso8601] })
        settings.update!(self_learning_daily_limit: limit)
        allow(client).to receive(:chat) { read_ids.size <= answered ? answer : Crm::Ai::Result.failure('timeout', usage: nil) }
        read_day(batch: 4)

        expect(read_ids.size).to eq(limit)
        expect(run.details).to include('stopped_daily_limit' => 1)
        expect(described_class.days(account, day + 1.day)).to eq([day + 1.day, day].map(&:iso8601))

        read_ids.clear
        settings.update!(self_learning_daily_limit: nil)
        allow(client).to receive(:chat).and_return(answer)
        run.update!(details: { 'daily' => 1, 'date' => (day + 1.day).iso8601, 'days' => [(day + 1.day).iso8601, day.iso8601] })
        read_day(batch: 4)
        expect(read_ids).to match_array(conversations.drop(answered).map(&:id))
        expect(CrmAiAuditReview.group(:status).count).to eq('rated' => 10)
      end
    end

    it 'reads the days one after the other, each conversation once, then learns' do
      today = Array.new(3) { answered_conversation(rated_inbox) }
      before = Array.new(3) { answered_conversation(rated_inbox) }
      Message.where(conversation: before).update_all('created_at = created_at - interval \'1 day\'') # rubocop:disable Rails/SkipsModelValidations
      learned = answered_conversation(create(:inbox, account: account))
      run.details['days'] = [day.iso8601, yesterday.iso8601]

      read_day(batch: 2)

      expect(read_ids).to eq([*today, *before, learned].map(&:id))
      expect(CrmAiAuditReview.group(:report_date).count).to eq(day => 3, yesterday => 3)
      expect(run).to have_attributes(items_processed: 7, rated_count: 6, stopped_code: nil)
      expect(run.details['days']).to be_empty
    end

    it 'keeps the day in the run when no AI had credit, and reads it all when one has' do
      conversations = Array.new(5) { answered_conversation(rated_inbox) }
      refused = Crm::Ai::Result.failure('payment_required', usage: nil, refused: true)
      allow(client).to receive(:chat) { read_ids.size <= 2 ? answer : refused }
      read_day(batch: 2)

      expect(run).to have_attributes(items_processed: 2, stopped_code: 'payment_required')
      expect(described_class.days(account, day + 1.day)).to eq([day + 1.day, day].map(&:iso8601))
      expect(CrmAiAuditReview.count).to eq(2)

      read_ids.clear
      allow(client).to receive(:chat).and_return(answer)
      run.update!(details: { 'daily' => 1, 'days' => [(day + 1.day).iso8601, day.iso8601] })
      read_day(batch: 2)
      expect(read_ids).to eq(conversations.drop(2).map(&:id))
    end
  end
end
