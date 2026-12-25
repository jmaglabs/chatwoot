require 'rails_helper'

RSpec.describe Notification::InboxSummaryService do
  subject(:summary) { described_class.new(user, account, timezone: 'America/Sao_Paulo').perform }

  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }
  let(:colleague) { create(:user, account: account) }
  let(:email_inbox) { create(:inbox, account: account, channel: create(:channel_email, account: account)) }
  let(:chat_inbox) { create(:inbox, account: account) }
  let(:chat_conversation) { create(:conversation, account: account, inbox: chat_inbox, assignee: user) }
  let(:email_conversation) { create(:conversation, account: account, inbox: email_inbox) }
  let(:now) { Time.utc(2026, 12, 17, 15) }

  around { |example| travel_to(now) { example.run } }

  def add_message(conversation, type, at, private: false)
    create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation,
                     message_type: type, private: private, created_at: at)
  end

  # Imported threads: no notification for anyone and no waiting_since. The
  # status goes in last, as a customer message reopens a resolved thread.
  def imported_conversation(status: :open, inbox: chat_inbox, assignee: colleague, seen_at: nil)
    create(:conversation, account: account, inbox: inbox, assignee: assignee).tap do |conversation|
      yield conversation if block_given?
      conversation.update_columns( # rubocop:disable Rails/SkipsModelValidations
        status: Conversation.statuses[status], waiting_since: nil, agent_last_seen_at: seen_at
      )
    end
  end

  before do
    [chat_inbox, email_inbox].each { |inbox| create(:inbox_member, user: user, inbox: inbox) }
    create(:inbox_member, user: colleague, inbox: chat_inbox)
    create(:notification, account: account, user: user, primary_actor: chat_conversation, notification_type: :conversation_mention)
    create(:notification, account: account, user: user, primary_actor: chat_conversation, notification_type: :conversation_assignment,
                          read_at: now)
    create(:notification, account: account, user: user, primary_actor: email_conversation, notification_type: :conversation_creation)
    create(:notification, account: account, user: user, primary_actor: email_conversation, snoozed_until: 1.day.from_now)
    create(:notification, account: create(:account), user: user)
  end

  describe 'unread' do
    before do
      add_message(chat_conversation, :incoming, 30.minutes.ago)
      chat_conversation.update_columns(agent_last_seen_at: 1.hour.ago) # rubocop:disable Rails/SkipsModelValidations
      imported_conversation(status: :resolved, seen_at: 2.days.ago) { |c| add_message(c, :incoming, 1.day.ago) }
      imported_conversation(seen_at: now) { |c| add_message(c, :incoming, 1.hour.ago) }
      add_message(email_conversation, :incoming, 1.hour.ago)
    end

    it 'counts the conversations with a customer message the team has not seen, imported ones included' do
      expect(summary[:unread]).to eq(total: 4, conversations: 2, emails: 1, mentions: 1)
    end

    it 'leaves out the conversations of inboxes the person cannot see' do
      hidden_inbox = create(:inbox, account: account)
      imported_conversation(inbox: hidden_inbox, assignee: nil) { |c| add_message(c, :incoming, 1.hour.ago) }

      expect(summary[:unread][:conversations]).to eq(2)
    end

    it 'shows an administrator the conversations of every inbox' do
      admin = create(:user, account: account, role: :administrator)
      hidden_inbox = create(:inbox, account: account)
      imported_conversation(inbox: hidden_inbox, assignee: nil) { |c| add_message(c, :incoming, 1.hour.ago) }

      result = described_class.new(admin, account).perform
      expect(result[:unread]).to eq(total: 3, conversations: 3, emails: 0, mentions: 0)
    end
  end

  describe 'assigned_to_me' do
    it 'counts the open conversations the user answers, with or without notification' do
      chat_conversation
      create(:conversation, account: account, inbox: chat_inbox, assignee: user)
      create(:conversation, account: account, inbox: chat_inbox, assignee: user, status: :resolved)

      expect(summary[:assigned_to_me]).to eq(2)
    end

    it 'also counts the conversations the user answers in Também atendem' do
      chat_conversation
      conversation = create(:conversation, account: account, inbox: chat_inbox, assignee: colleague)
      conversation.conversation_co_assignees.create!(user: user)

      expect(summary[:assigned_to_me]).to eq(2)
    end
  end

  describe 'waiting' do
    before do
      add_message(chat_conversation, :incoming, 30.minutes.ago)
      imported_conversation do |c|
        add_message(c, :incoming, 3.days.ago)
        add_message(c, :outgoing, 2.5.days.ago)
        add_message(c, :incoming, 2.days.ago)
        add_message(c, :incoming, 1.day.ago)
        add_message(c, :activity, 1.hour.ago)
        add_message(c, :outgoing, 30.minutes.ago, private: true)
      end
    end

    it 'groups the open conversations whose last public message is from the customer, imported ones included' do
      expect(summary[:waiting][:count]).to eq(2)
      expect(summary[:waiting][:oldest_since]).to eq(2.days.ago.iso8601)
      expect(summary[:waiting][:buckets]).to eq(
        [{ key: 'under_1h', count: 1 }, { key: '1h_4h', count: 0 }, { key: '4h_24h', count: 0 }, { key: 'over_24h', count: 1 }]
      )
    end

    it 'leaves out answered, closed and hidden conversations' do
      imported_conversation do |c|
        add_message(c, :incoming, 2.hours.ago)
        add_message(c, :outgoing, 1.hour.ago)
      end
      imported_conversation(status: :resolved) { |c| add_message(c, :incoming, 2.hours.ago) }
      imported_conversation(inbox: create(:inbox, account: account), assignee: nil) { |c| add_message(c, :incoming, 2.hours.ago) }
      imported_conversation { |c| add_message(c, :template, 1.hour.ago) }

      expect(summary[:waiting][:count]).to eq(2)
    end

    it 'says when nobody waits' do
      add_message(chat_conversation, :outgoing, 10.minutes.ago)
      Conversation.where.not(id: chat_conversation.id).update_all(status: Conversation.statuses[:resolved]) # rubocop:disable Rails/SkipsModelValidations

      expect(summary[:waiting]).to include(count: 0, oldest_since: nil)
    end
  end

  it 'counts follow-ups due today' do
    flow = create(:crm_followup_flow, account: account)
    create(:crm_followup_run, flow: flow, conversation: chat_conversation, status: :waiting, wake_at: 2.hours.from_now)

    expect(summary[:followups_today]).to eq(1)
  end

  it 'counts only what belongs to this account' do
    other_account = create(:account)
    foreign_conversation = create(:conversation, account: other_account, assignee: user)
    create(:inbox_member, user: user, inbox: foreign_conversation.inbox)
    add_message(foreign_conversation, :incoming, 1.hour.ago)
    create(:notification, account: other_account, user: user, primary_actor: foreign_conversation,
                          notification_type: :conversation_mention)

    expect(summary[:unread]).to eq(total: 2, conversations: 0, emails: 1, mentions: 1)
    expect(summary[:assigned_to_me]).to eq(1)
    expect(summary[:waiting][:count]).to eq(0)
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
