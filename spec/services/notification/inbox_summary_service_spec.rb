require 'rails_helper'

RSpec.describe Notification::InboxSummaryService do
  subject(:summary) { described_class.new(user, account, timezone: 'America/Sao_Paulo').perform }

  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }
  let(:email_inbox) { create(:inbox, account: account, channel: create(:channel_email, account: account)) }
  let(:chat_inbox) { create(:inbox, account: account) }
  let(:chat_conversation) { create(:conversation, account: account, inbox: chat_inbox, assignee: user) }
  let(:email_conversation) { create(:conversation, account: account, inbox: email_inbox) }
  let(:now) { Time.utc(2026, 12, 17, 15) }

  around { |example| travel_to(now) { example.run } }

  before do
    create(:notification, account: account, user: user, primary_actor: chat_conversation, notification_type: :conversation_mention)
    create(:notification, account: account, user: user, primary_actor: chat_conversation, notification_type: :conversation_assignment,
                          read_at: now)
    create(:notification, account: account, user: user, primary_actor: email_conversation, notification_type: :conversation_creation)
    create(:notification, account: account, user: user, primary_actor: email_conversation, snoozed_until: 1.day.from_now)
    create(:notification, account: create(:account), user: user)
  end

  it 'counts the unread items by type, as the tabs of the list do' do
    expect(summary[:unread]).to eq(total: 2, conversations: 1, emails: 1, mentions: 1)
  end

  it 'counts the conversations assigned to the user, read or not' do
    expect(summary[:assigned_to_me]).to eq(1)
  end

  it 'also counts the conversations the user answers in Também atendem' do
    colleague = create(:user, account: account)
    create(:inbox_member, user: colleague, inbox: email_inbox)
    create(:inbox_member, user: user, inbox: email_inbox)
    email_conversation.update!(assignee: colleague)
    email_conversation.conversation_co_assignees.create!(user: user)

    expect(summary[:assigned_to_me]).to eq(2)
  end

  it 'groups the conversations waiting for a reply by how long they wait' do
    chat_conversation.update_columns(waiting_since: 30.minutes.ago) # rubocop:disable Rails/SkipsModelValidations
    email_conversation.update_columns(waiting_since: 2.days.ago) # rubocop:disable Rails/SkipsModelValidations

    expect(summary[:waiting][:count]).to eq(2)
    expect(summary[:waiting][:oldest_since]).to eq(2.days.ago.iso8601)
    expect(summary[:waiting][:buckets]).to eq(
      [{ key: 'under_1h', count: 1 }, { key: '1h_4h', count: 0 }, { key: '4h_24h', count: 0 }, { key: 'over_24h', count: 1 }]
    )
  end

  it 'leaves out conversations that nobody waits for' do
    Conversation.where(account_id: account.id).update_all(waiting_since: nil) # rubocop:disable Rails/SkipsModelValidations

    expect(summary[:waiting]).to include(count: 0, oldest_since: nil)
  end

  it 'counts follow-ups due today' do
    flow = create(:crm_followup_flow, account: account)
    create(:crm_followup_run, flow: flow, conversation: chat_conversation, status: :waiting, wake_at: 2.hours.from_now)

    expect(summary[:followups_today]).to eq(1)
  end

  it 'counts only what belongs to the user in this account' do
    other_user = create(:user, account: account)
    other_conversation = create(:conversation, account: account, inbox: chat_inbox, assignee: other_user)
    create(:notification, account: account, user: other_user, primary_actor: other_conversation,
                          notification_type: :conversation_mention)
    other_account = create(:account)
    foreign_conversation = create(:conversation, account: other_account, assignee: user)
    create(:notification, account: other_account, user: user, primary_actor: foreign_conversation,
                          notification_type: :conversation_mention)
    Conversation.update_all(waiting_since: 2.hours.ago) # rubocop:disable Rails/SkipsModelValidations

    expect(summary[:unread]).to eq(total: 2, conversations: 1, emails: 1, mentions: 1)
    expect(summary[:assigned_to_me]).to eq(1)
    expect(summary[:waiting][:count]).to eq(2)
  end

  it 'returns the volume per hour of the last 24 hours and per day of the last 7 days' do
    volume = summary[:volume]

    expect(volume[:last_24h].size).to eq(25)
    expect(volume[:last_7d].size).to eq(7)
    expect(volume[:last_24h].sum { |slot| slot[:count] }).to eq(4)
    expect(volume[:last_7d].last).to eq(at: '2026-12-17', count: 4)
    expect(volume[:last_24h].last).to eq(at: '2026-12-17T12:00:00-03:00', count: 4)
  end
end
