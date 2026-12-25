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
    Crm::Ai::Result.success(content: { items: [], company: [], memories: [], scores: scores, summary: 'Bom.', improvement: 'Nada.',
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
end
