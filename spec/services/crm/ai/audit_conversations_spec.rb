require 'rails_helper'

RSpec.describe Crm::Ai::AuditConversations do
  let(:account) { create(:account) }
  let(:zone) { ActiveSupport::TimeZone['America/Sao_Paulo'] }
  let(:attendant) { create(:user, account: account, role: :agent) }
  let(:period) { described_class.new(account, since: Date.new(2026, 12, 10), until_date: Date.new(2026, 12, 20)) }

  def answered(at:, sender: attendant, private: false)
    conversation = create(:conversation, account: account)
    create(:message, conversation: conversation, account: account, inbox: conversation.inbox, content: 'Oi', created_at: at - 1.minute)
    create(:message, conversation: conversation, account: account, inbox: conversation.inbox, message_type: :outgoing,
                     sender: sender, private: private, content: 'Olá!', created_at: at)
    conversation
  end

  def review(conversation, day, **attributes)
    create(:crm_ai_audit_review, account: account, subject: conversation, conversation: conversation, report_date: day, **attributes)
  end

  it 'lists the conversations answered in the period with the state of their audit' do
    fresh = answered(at: zone.local(2026, 12, 19, 10))
    rated = answered(at: zone.local(2026, 12, 18, 10))
    marked = answered(at: zone.local(2026, 12, 12, 10))
    answered(at: zone.local(2026, 12, 9, 23, 30)) # the day before the period
    answered(at: zone.local(2026, 12, 15, 10), private: true) # only a private note
    review(rated, Date.new(2026, 12, 18), score: 7.5, summary: 'Bom atendimento.')
    review(marked, Date.new(2026, 12, 12), reaudit_requested_at: Time.current)
    review(fresh, Date.new(2026, 12, 1)) # rated before the period

    expect(period.counts).to eq(none: 1, marked: 1, audited: 1, all: 3)
    expect(period.page('none', 1)[:payload].pluck(:id)).to eq([fresh.id])

    page = period.page('all', 1)
    expect(page[:payload].pluck(:id, :state)).to eq([[fresh.id, 'none'], [rated.id, 'audited'], [marked.id, 'marked']])
    expect(page[:payload].second).to include(display_id: rated.display_id, inbox_name: rated.inbox.name,
                                             audit: include(date: '2026-12-18', score: 7.5, summary: 'Bom atendimento.'))
    expect(page[:meta]).to include(state: 'all', page: 1, pages: 1, per_page: 25)
  end

  it 'lists as without an audit, to be rated, a conversation whose rating failed' do
    failed = answered(at: zone.local(2026, 12, 19, 10))
    marked = answered(at: zone.local(2026, 12, 18, 10))
    review(failed, Date.new(2026, 12, 19), status: 'error', score: nil)
    review(marked, Date.new(2026, 12, 18), status: 'error', score: nil, reaudit_requested_at: Time.current)

    expect(period.counts).to eq(none: 1, marked: 1, audited: 0, all: 2)
    expect(period.page('none', 1)[:payload].pluck(:id, :state)).to eq([[failed.id, 'none']])
    expect(period.targets).to eq([[failed.id, Date.new(2026, 12, 19)], [marked.id, Date.new(2026, 12, 18)]])
  end

  it 'falls back to the conversations without an audit and keeps the page in range' do
    answered(at: zone.local(2026, 12, 19, 10))

    expect(period.page('anything', 9)[:meta]).to include(state: 'none', page: 1, pages: 1)
  end

  it 'gives the conversations to audit with the day to rate them, newest first' do
    late = answered(at: zone.local(2026, 12, 20, 23, 50)) # 02:50 UTC of the next day
    marked = answered(at: zone.local(2026, 12, 19, 10))
    rated = answered(at: zone.local(2026, 12, 18, 10))
    review(marked, Date.new(2026, 12, 11), reaudit_requested_at: Time.current)
    review(rated, Date.new(2026, 12, 18))

    expect(period.targets).to eq([[late.id, Date.new(2026, 12, 20)], [marked.id, Date.new(2026, 12, 11)]])
    expect(period.targets([rated.id, marked.id])).to eq([[marked.id, Date.new(2026, 12, 11)]])
    expect(period.pending_count).to eq(2)
  end

  it 'marks and unmarks the latest review of the period' do
    conversation = answered(at: zone.local(2026, 12, 19, 10))
    older = review(conversation, Date.new(2026, 12, 11))
    latest = review(conversation, Date.new(2026, 12, 19))
    other = answered(at: zone.local(2026, 12, 19, 11))

    expect(period.mark([conversation.id, other.id], marked: true)).to eq(1)
    expect(latest.reload.reaudit_requested_at).to be_present
    expect(older.reload.reaudit_requested_at).to be_nil
    expect(period.counts).to include(marked: 1, none: 1)

    period.mark([conversation.id], marked: false)
    expect(latest.reload.reaudit_requested_at).to be_nil
  end

  it 'only sees the conversations of the account' do
    other_account = create(:account)
    conversation = create(:conversation, account: other_account)
    create(:message, conversation: conversation, account: other_account, inbox: conversation.inbox, message_type: :outgoing,
                     content: 'Olá', created_at: zone.local(2026, 12, 19, 10))

    expect(period.counts[:all]).to eq(0)
  end
end
