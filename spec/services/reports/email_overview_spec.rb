require 'rails_helper'

RSpec.describe Reports::EmailOverview do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent, display_name: 'Ana') }
  let(:email_inbox) { create(:channel_email, account: account, email: 'contato@exemplo.test').inbox }
  let(:other_email_inbox) { create(:channel_email, account: account, email: 'vendas@exemplo.test').inbox }
  let(:web_inbox) { create(:inbox, account: account) }
  let(:email_conversation) { create(:conversation, account: account, inbox: email_inbox) }
  let(:answered_conversation) { create(:conversation, account: account, inbox: other_email_inbox) }
  let(:web_conversation) { create(:conversation, account: account, inbox: web_inbox) }
  let(:imported_conversation) { create(:conversation, account: account, inbox: email_inbox) }

  def message(conversation, type, **attributes)
    create(:message, account: account, inbox: conversation.inbox, conversation: conversation, message_type: type, **attributes)
  end

  def overview(**)
    described_class.new(account: account, time_zone: 'America/Sao_Paulo', **).perform
  end

  before do
    message(email_conversation, :incoming, content_attributes: { email: { date: 5.minutes.ago.iso8601 } })
    message(answered_conversation, :incoming)
    message(answered_conversation, :outgoing, sender: agent)
    message(answered_conversation, :outgoing, sender: agent, status: :failed)
    message(answered_conversation, :outgoing, sender: agent, private: true)
    message(web_conversation, :incoming)
    message(web_conversation, :outgoing, sender: agent)
    message(imported_conversation, :incoming, content_attributes: { email: { date: 3.days.ago.iso8601 } })
    create(:reporting_event, account: account, inbox: other_email_inbox, conversation: answered_conversation, user: agent,
                             name: 'first_response', value: 600)
    create(:reporting_event, account: account, inbox: web_inbox, conversation: web_conversation, user: agent,
                             name: 'first_response', value: 30)
    create(:reporting_event, account: account, inbox: email_inbox, conversation: email_conversation, user: agent,
                             name: 'conversation_resolved', value: 7200)
  end

  it 'counts only email inboxes, without the imported history' do
    totals = overview[:totals]

    expect(totals).to include(received: 2, sent: 2, failed: 1, threads: 2, first_response_avg: 600, first_response_count: 1,
                              resolution_avg: 7200, resolution_count: 1)
  end

  it 'lists what still waits for an answer, outside spam and trash' do
    trashed = create(:conversation, account: account, inbox: email_inbox)
    message(trashed, :incoming)
    MailboxThreadState.create!(account: account, conversation: trashed, folder: 'trash', moved_at: Time.current)

    awaiting = overview[:awaiting]

    expect(awaiting[:count]).to eq(1)
    expect(awaiting[:oldest_waiting_since]).to eq(email_conversation.reload.waiting_since.utc.iso8601)
  end

  it 'splits the numbers by email inbox and by agent' do
    result = overview

    expect(result[:by_inbox]).to contain_exactly(
      include(id: email_inbox.id, email: 'contato@exemplo.test', received: 1, sent: 0, awaiting: 1),
      include(id: other_email_inbox.id, received: 1, sent: 2, awaiting: 0, first_response_avg: 600)
    )
    expect(result[:by_agent]).to eq([{ id: agent.id, name: 'Ana', replies: 2, threads: 1, first_response_avg: 600 }])
  end

  it 'limits every number to the chosen inbox' do
    result = overview(inbox: email_inbox)

    expect(result[:totals]).to include(received: 1, sent: 0, threads: 1)
    expect(result[:by_inbox].pluck(:id)).to eq([email_inbox.id])
    expect(result[:by_agent]).to eq([])
  end

  it 'leaves out what happened before the period' do
    travel_to(10.days.from_now) do
      expect(overview(days: 7)[:totals]).to include(received: 0, sent: 0, threads: 0)
      expect(overview(days: 30)[:totals]).to include(received: 2, sent: 2)
    end
  end

  it 'gives one row per day with received and sent emails' do
    daily = overview(days: 7)[:daily]

    expect(daily.size).to eq(7)
    expect(daily.last).to include(received: 2, sent: 2)
    expect(daily.first).to include(received: 0, sent: 0)
  end

  it 'falls back to 30 days for an unknown period and has no daily rows for one day' do
    expect(overview(days: 'drop table')[:days]).to eq(30)
    expect(overview(days: 1)[:daily]).to eq([])
  end

  it 'never reads another account' do
    other = create(:account)
    other_inbox = create(:channel_email, account: other).inbox
    other_conversation = create(:conversation, account: other, inbox: other_inbox)
    create(:message, account: other, inbox: other_inbox, conversation: other_conversation, message_type: :incoming)

    expect(overview[:totals][:received]).to eq(2)
    expect(overview[:by_inbox].pluck(:id)).not_to include(other_inbox.id)
  end
end
