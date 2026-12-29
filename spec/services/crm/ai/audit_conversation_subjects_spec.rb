require 'rails_helper'

# Which conversations the daily audit rates by status, and the ones that wait for theirs.
# Every AI call is a stub: no provider is called.
RSpec.describe Crm::Ai::AuditConversationSubjects do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:zone) { Time.find_zone('America/Sao_Paulo') }
  let(:date) { Date.new(2026, 12, 14) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:attendant) { create(:user, account: account, role: :agent) }
  let(:prompts) { [] }
  let(:setting) { CrmAiAuditSetting.for!(account) }
  let!(:curator) { create(:crm_ai_setting, :active, account: account, self_learning_daily_limit: nil) }

  before do
    setting.update!(enabled: true)
    asked = prompts
    allow(Crm::Ai::Client).to receive_messages(new: client, account_blocked_reason: nil)
    allow(client).to receive(:chat) do |**request|
      asked << request
      answer
    end
  end

  def answer
    scores = CrmAiAuditCriterion.where(account_id: account.id).pluck(:id).to_h { |id| [id.to_s, 8] }
    Crm::Ai::Result.success(content: { items: [], company: [], scores: scores, summary: 'Bom.', improvement: 'Nada.', excerpt: 'Oi',
                                       rule: nil }.to_json, usage: nil)
  end

  def at(day, hour = 14)
    zone.local(day.year, day.month, day.day, hour)
  end

  def customer(conversation, day, text = 'Meu pedido atrasou')
    create(:message, conversation: conversation, account: account, inbox: conversation.inbox, content: text, created_at: at(day))
  end

  def reply(conversation, day, text = 'Vou verificar.')
    create(:message, conversation: conversation, account: account, inbox: conversation.inbox, message_type: :outgoing,
                     sender: attendant, content: text, created_at: at(day, 15))
  end

  def move(conversation, status)
    conversation.update_columns(status: status) # rubocop:disable Rails/SkipsModelValidations
  end

  def talk(status, day = date)
    create(:conversation, account: account).tap do |conversation|
      customer(conversation, day)
      reply(conversation, day)
      move(conversation, status)
    end
  end

  def audit(day)
    travel_to(at(day, 23)) { Crm::Ai::DailyAudit.new(account, date: day).perform }
  end

  def rated
    CrmAiAuditReview.rated.pluck(:subject_id)
  end

  it 'rates the resolved and the snoozed ones, and the others wait' do
    finished = [talk(:resolved), talk(:snoozed)]
    others = [talk(:open), talk(:pending)]

    expect(audit(date)).to eq(2)

    expect(rated).to match_array(finished.map(&:id))
    expect(CrmAiAuditWait.pluck(:conversation_id, :since)).to match_array(others.map { |row| [row.id, date] })
  end

  it 'rates the other ones when an administrator includes them' do
    setting.update!(conversation_statuses: Conversation.statuses.keys)
    Conversation.statuses.each_key { |status| talk(status) }

    expect(audit(date)).to eq(4)
    expect(CrmAiAuditWait.count).to eq(0)
  end

  it 'rates one resolved days later once, from its first day not rated, even without a new reply' do
    conversation = talk(:open)
    reply(conversation, date + 1, 'Chega amanhã.')
    move(conversation, :open)
    expect([audit(date), audit(date + 1), audit(date + 2)]).to eq([0, 0, 0])

    move(conversation, :resolved)
    expect([audit(date + 3), audit(date + 4)]).to eq([1, 0])

    expect(CrmAiAuditReview.sole).to have_attributes(report_date: date + 3, since: date, agent_id: attendant.id)
    expect(prompts.sole[:prompt]).to include('Meu pedido atrasou', 'Vou verificar.', 'Chega amanhã.')
    expect(CrmAiAuditWait.count).to eq(0)
  end

  it 'never rates by itself a conversation answered before the audit saw it' do
    talk(:resolved, date - 1)

    expect(audit(date)).to eq(0)
    expect(client).not_to have_received(:chat)
  end

  it 'does not rate again a day left behind that a later rating already read' do
    conversation = talk(:open)
    audit(date)
    move(conversation, :resolved)

    expect([audit(date + 1), audit(date)]).to eq([1, 0])
    expect(client).to have_received(:chat).once
  end

  it 'does not wait with a day left behind when a later day was already rated' do
    conversation = talk(:open)
    customer(conversation, date + 1, 'E o outro pedido?')
    reply(conversation, date + 1, 'Já saiu.')
    move(conversation, :resolved)
    expect(audit(date + 1)).to eq(1)

    move(conversation, :open)
    expect(audit(date)).to eq(0)
    expect(CrmAiAuditWait.count).to eq(0)
    move(conversation, :resolved)
    expect(audit(date + 3)).to eq(0)
    expect(client).to have_received(:chat).once
  end

  it 'does not wait when the AI does not answer the new rating of one open again' do
    conversation = talk(:resolved)
    audit(date)
    CrmAiAuditReview.sole.update!(reaudit_requested_at: Time.current)
    move(conversation, :open)
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('timeout', usage: nil))
    expect(audit(date)).to eq(0)

    expect(CrmAiAuditWait.count).to eq(0)
    move(conversation, :resolved)
    expect(audit(date + 1)).to eq(0)
    expect(client).to have_received(:chat).twice
    expect(CrmAiAuditReview.sole).to have_attributes(status: 'rated', report_date: date)
  end

  it 'keeps waiting with what was answered after the day it rated' do
    conversation = talk(:open)
    audit(date)
    customer(conversation, date + 1, 'E o outro pedido?')
    reply(conversation, date + 1, 'Já saiu.')
    move(conversation, :resolved)

    expect(audit(date)).to eq(1)
    expect(CrmAiAuditWait.sole.since).to eq(date + 1)
    expect(audit(date + 1)).to eq(1)
    expect(prompts.last[:prompt]).to include('Já saiu.')
    expect(prompts.last[:prompt]).not_to include('Vou verificar.')
    expect(CrmAiAuditWait.count).to eq(0)
  end

  it 'goes on in batches with the ones that waited, each one once' do
    waited = Array.new(3) { talk(:open) }
    audit(date)
    waited.each { |conversation| move(conversation, :resolved) }
    today = Array.new(2) { talk(:resolved, date + 1) }
    run = CrmAiBackgroundRun.create!(account: account, kind: 'daily_audit', status: 'running', started_at: Time.current)

    batches = Array.new(3) do
      audit = Crm::Ai::DailyAudit.new(account, date: date + 1)
      [audit.perform(run: run, batch: 2).tap { run.save! }, audit.more?]
    end

    expect(batches).to eq([[2, true], [2, true], [1, false]])
    expect(rated).to match_array((waited + today).map(&:id))
    expect(client).to have_received(:chat).exactly(5).times
  end

  it 'leaves for the next day the ones the daily limit cut' do
    waited = Array.new(2) { talk(:open) }
    audit(date)
    waited.each { |conversation| move(conversation, :resolved) }
    curator.update!(self_learning_daily_limit: 1)

    expect([audit(date + 1), audit(date + 2), audit(date + 3)]).to eq([1, 1, 0])
    expect(rated).to match_array(waited.map(&:id))
  end

  it 'does not pay again every day for an answer it cannot read, but asks again when there was none' do
    unread, unanswered = Array.new(2) { talk(:open) }
    audit(date)
    [unread, unanswered].each { |conversation| move(conversation, :resolved) }
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: 'sem nota', usage: nil),
                                               Crm::Ai::Result.failure('timeout', usage: nil), answer)

    audit(date + 1)
    expect(CrmAiAuditWait.pluck(:conversation_id)).to eq([unanswered.id])
    expect(audit(date + 2)).to eq(1)
    expect(client).to have_received(:chat).exactly(3).times
  end

  it 'stops waiting when only who the audit does not rate answered' do
    setting.update!(audience: 'ai')
    conversation = talk(:open)
    audit(date)
    move(conversation, :resolved)

    expect(audit(date + 1)).to eq(0)
    expect(CrmAiAuditWait.count).to eq(0)
  end

  describe 'at least one message of the customer' do
    it 'counts from the last rating on' do
      conversation = talk(:resolved)
      audit(date)
      reply(conversation, date + 1, 'Aproveite a promoção!')
      move(conversation, :resolved)
      expect(audit(date + 1)).to eq(0)
      expect(CrmAiAuditReview.find_by(report_date: date + 1)).to have_attributes(status: 'no_customer', score: nil)

      customer(conversation, date + 2, 'Quero sim')
      reply(conversation, date + 3, 'Reservado.')
      move(conversation, :resolved)
      expect(audit(date + 3)).to eq(1)
      expect(client).to have_received(:chat).twice
    end

    it 'counts what the customer wrote after the last reading of the same day' do
      conversation = talk(:resolved)
      audit(date)
      create(:message, conversation: conversation, account: account, inbox: conversation.inbox, created_at: at(date, 23) + 30.minutes)
      reply(conversation, date + 1)
      move(conversation, :resolved)

      expect(audit(date + 1)).to eq(1)
    end
  end

  describe 'the other readings' do
    let(:part) { Crm::Ai::AuditPart.new(account, now: at(date + 5)) }

    def evaluate
      travel_to(at(date + 5)) { Crm::Ai::SelfLearningRequest.targets(account, only: 'evaluate', range: Range.new(nil, Time.current)).scope.to_a }
    end

    it 'rates in a period only the chosen statuses, and not what a later rating already read' do
      open = talk(:open)
      resolved = talk(:resolved)
      waited = talk(:open)
      expect(evaluate).to eq([resolved])
      expect(part.for(open)).to be_nil
      expect(part.for(resolved)).to have_attributes(date: date)

      CrmAiAuditWait.start!(account, [waited.id], date)
      move(waited, :resolved)
      expect(audit(date + 3)).to eq(1)
      expect(evaluate).to eq([resolved])
      expect(part.for(waited)).to be_nil
      list = Crm::Ai::AuditConversations.new(account, since: date, until_date: date + 1)
      expect(list.counts).to include(none: 2, audited: 1)
    end

    it 'rates any conversation an administrator picks, which is then not rated again when it is resolved' do
      conversation = talk(:open)
      audit(date)

      expect(Crm::Ai::DailyAudit.new(account, date: date, only: [conversation.id]).perform).to eq(1)
      move(conversation, :resolved)
      expect(audit(date + 1)).to eq(0)
      expect(client).to have_received(:chat).once
    end

    it 'reads the same days when a rating is done again' do
      conversation = talk(:open)
      audit(date)
      move(conversation, :resolved)
      audit(date + 1)
      CrmAiAuditReview.sole.update!(reaudit_requested_at: Time.current)
      move(conversation, :open)

      expect(Crm::Ai::DailyAudit.new(account, date: date + 1).perform).to eq(1)
      expect(prompts.last[:prompt]).to include('Vou verificar.')
      expect(CrmAiAuditReview.sole).to have_attributes(since: date, reaudit_requested_at: nil)
    end
  end

  it 'learns from a conversation in the same call that rates it, when it is finished' do
    curator.update!(self_learning_enabled: true, self_learning_checked_until: at(date, 1))
    conversation = talk(:open)
    conversation.update_columns(updated_at: at(date, 15)) # rubocop:disable Rails/SkipsModelValidations
    learn = ->(day) { travel_to(at(day, 23)) { Crm::Ai::SelfLearning.new(account).perform } }
    audit(date)
    learn.call(date)
    expect(client).not_to have_received(:chat)

    conversation.update_columns(status: :resolved, updated_at: at(date + 1, 10)) # rubocop:disable Rails/SkipsModelValidations
    audit(date + 1)
    learn.call(date + 1)
    expect(prompts.sole[:system]).to include('# Job 1: knowledge', '# Job 2: audit')
    expect(CrmAiLearningRead.pluck(:conversation_id)).to eq([conversation.id])
  end
end
