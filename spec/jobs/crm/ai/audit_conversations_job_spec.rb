require 'rails_helper'

# Every AI call is a stub: no provider is called.
RSpec.describe Crm::Ai::AuditConversationsJob do
  let(:account) { create(:account) }
  let(:zone) { ActiveSupport::TimeZone['America/Sao_Paulo'] }
  let(:attendant) { create(:user, account: account, role: :agent) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:criteria) { CrmAiAuditCriterion.where(account_id: account.id).ordered.to_a }
  let(:run) { CrmAiBackgroundRun.create!(account: account, kind: 'audit_on_demand', status: 'running', started_at: 1.minute.ago) }

  before do
    CrmAiAuditSetting.for!(account) # off: an audit by hand runs anyway
    create(:crm_ai_setting, :active, account: account)
    allow(Crm::Ai::Client).to receive_messages(new: client, account_blocked_reason: nil)
  end

  # The yes/no criteria do not apply (nil), so the score is the one given.
  def answer(score)
    scores = criteria.to_h { |criterion| [criterion.id.to_s, criterion.scale == 'yes_no' ? nil : score] }
    Crm::Ai::Result.success(content: { scores: scores, summary: "Nota #{score}", improvement: 'Confirme o pedido.', excerpt: 'Olá' }.to_json,
                            usage: nil)
  end

  def answered(at)
    conversation = create(:conversation, account: account)
    create(:message, conversation: conversation, account: account, inbox: conversation.inbox, content: 'Oi', created_at: at - 1.minute)
    create(:message, conversation: conversation, account: account, inbox: conversation.inbox, message_type: :outgoing,
                     sender: attendant, content: 'Olá!', created_at: at)
    conversation
  end

  it 'rates the chosen conversations day by day in one run' do
    first = answered(zone.local(2026, 12, 18, 10))
    second = answered(zone.local(2026, 12, 19, 10))
    allow(client).to receive(:chat).and_return(answer(8))

    described_class.perform_now(account.id, run.id, [[first.id, '2026-12-18'], [second.id, '2026-12-19']])

    expect(CrmAiAuditReview.order(:report_date).pluck(:subject_id, :report_date, :status))
      .to eq([[first.id, Date.new(2026, 12, 18), 'rated'], [second.id, Date.new(2026, 12, 19), 'rated']])
    expect(run.reload).to have_attributes(status: 'ok', items_processed: 2, details: { 'conversations' => 2 })
  end

  it 'rates a marked review again, and keeps the old one when the new rating fails' do
    conversation = answered(zone.local(2026, 12, 19, 10))
    other = answered(zone.local(2026, 12, 19, 11))
    marked = create(:crm_ai_audit_review, account: account, subject: conversation, conversation: conversation,
                                          report_date: Date.new(2026, 12, 19), score: 3, summary: 'Antiga', reaudit_requested_at: Time.current)
    failed = create(:crm_ai_audit_review, account: account, subject: other, conversation: other, report_date: Date.new(2026, 12, 19),
                                          score: 4, summary: 'Fica', reaudit_requested_at: Time.current)
    allow(client).to receive(:chat).and_return(answer(9), Crm::Ai::Result.success(content: 'sem json', usage: nil))

    described_class.perform_now(account.id, run.id, [[conversation.id, '2026-12-19'], [other.id, '2026-12-19']])

    expect(marked.reload).to have_attributes(score: 9, summary: 'Nota 9', reaudit_requested_at: nil, status: 'rated')
    expect(failed.reload).to have_attributes(score: 4, summary: 'Fica', status: 'rated')
    expect(failed.reaudit_requested_at).to be_present
    expect(CrmAiAuditReview.count).to eq(2)
  end

  it 'does not rate again what was rated meanwhile and stops when the AI is blocked' do
    conversation = answered(zone.local(2026, 12, 19, 10))
    create(:crm_ai_audit_review, account: account, subject: conversation, conversation: conversation, report_date: Date.new(2026, 12, 19))
    allow(client).to receive(:chat)

    described_class.perform_now(account.id, run.id, [[conversation.id, '2026-12-19']])
    expect(client).not_to have_received(:chat)

    blocked_run = CrmAiBackgroundRun.create!(account: account, kind: 'audit_on_demand', status: 'running', started_at: Time.current)
    allow(Crm::Ai::Client).to receive(:account_blocked_reason).and_return(:blocked_budget)
    described_class.perform_now(account.id, blocked_run.id, [[answered(zone.local(2026, 12, 18, 10)).id, '2026-12-18']])
    expect(blocked_run.reload).to have_attributes(status: 'skipped', skip_reason: 'blocked_budget')
  end

  it 'skips a run that is not running any more' do
    run.update!(status: 'ok')
    allow(Crm::Ai::DailyAudit).to receive(:new)

    described_class.perform_now(account.id, run.id, [[1, '2026-12-19']])

    expect(Crm::Ai::DailyAudit).not_to have_received(:new)
  end
end
