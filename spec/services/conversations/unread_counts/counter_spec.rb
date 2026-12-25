require 'rails_helper'

RSpec.describe Conversations::UnreadCounts::Counter do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:visible_inbox) { create(:inbox, account: account) }
  let(:hidden_inbox) { create(:inbox, account: account) }
  let(:label) { create(:label, account: account, title: 'billing', show_on_sidebar: true) }
  let(:hidden_label) { create(:label, account: account, title: 'internal', show_on_sidebar: false) }
  let(:visible_team) { create(:team, account: account, allow_auto_assign: false) }
  let(:store) { Conversations::UnreadCounts::Store }

  before do
    create(:inbox_member, user: agent, inbox: visible_inbox)
    create(:team_member, user: agent, team: visible_team)
  end

  after do
    store.clear_account!(account.id)
  end

  it 'builds the base cache on demand' do
    create_unread_conversation(account: account, inbox: visible_inbox, labels: [label.title], team: visible_team)

    described_class.new(account: account, user: agent).perform

    expect(store.base_ready?(account.id)).to be(true)
  end

  it 'uses a Redis lock while building the base cache on demand' do
    lock_key = "UNREAD_CONVERSATIONS::V1::ACCOUNT::#{account.id}::BUILD_LOCK::BASE"
    lock_manager = instance_double(Redis::LockManager)
    allow(Redis::LockManager).to receive(:new).and_return(lock_manager)
    allow(lock_manager).to receive(:with_lock).with(lock_key, described_class::BUILD_LOCK_TTL).and_yield.and_return(true)

    create_unread_conversation(account: account, inbox: visible_inbox, labels: [label.title], team: visible_team)

    described_class.new(account: account, user: agent).perform

    expect(lock_manager).to have_received(:with_lock).with(lock_key, described_class::BUILD_LOCK_TTL)
  end

  it 'waits instead of rebuilding when another process owns the base build lock' do
    lock_manager = instance_double(Redis::LockManager, with_lock: false)
    counter = described_class.new(account: account, user: agent)

    allow(Redis::LockManager).to receive(:new).and_return(lock_manager)
    allow(counter).to receive(:wait_for_cache_ready) { store.mark_base_ready!(account.id) }
    expect(Conversations::UnreadCounts::Builder).not_to receive(:new)

    counter.perform

    expect(counter).to have_received(:wait_for_cache_ready)
    expect(store.base_ready?(account.id)).to be(true)
  end

  it 'counts unread conversations only across inboxes visible to a normal agent' do
    create_unread_conversation(account: account, inbox: visible_inbox, labels: [label.title], team: visible_team)
    create_unread_conversation(account: account, inbox: hidden_inbox, labels: [label.title], team: visible_team)

    result = described_class.new(account: account, user: agent).perform

    expect(result).to eq(
      all_count: 1,
      inboxes: { visible_inbox.id.to_s => 1 },
      labels: { label.id.to_s => 1 },
      teams: { visible_team.id.to_s => 1 },
      groups_count: 0
    )
  end

  it 'keeps email inboxes out of the conversation totals but keeps their own count for the Webmail' do
    email_inbox = create(:channel_email, account: account).inbox
    create_unread_conversation(account: account, inbox: visible_inbox, labels: [label.title], team: visible_team)
    create_unread_conversation(account: account, inbox: email_inbox, labels: [label.title], team: visible_team)

    result = described_class.new(account: account, user: admin).perform

    expect(result).to eq(
      all_count: 1,
      inboxes: { visible_inbox.id.to_s => 1, email_inbox.id.to_s => 1 },
      labels: { label.id.to_s => 1 },
      teams: { visible_team.id.to_s => 1 },
      groups_count: 0
    )
  end

  context 'with a phone inbox' do
    include_context 'with Twilio voice encryption'

    it 'never counts the conversations of its calls' do
      phone_inbox = create(:channel_twilio_voice, account: account).inbox
      create(:inbox_member, user: agent, inbox: phone_inbox)
      create_unread_conversation(account: account, inbox: visible_inbox, labels: [label.title], team: visible_team)
      create_unread_conversation(account: account, inbox: phone_inbox, labels: [label.title], team: visible_team)

      [admin, agent].each do |user|
        expect(described_class.new(account: account, user: user).perform).to eq(
          all_count: 1,
          inboxes: { visible_inbox.id.to_s => 1 },
          labels: { label.id.to_s => 1 },
          teams: { visible_team.id.to_s => 1 },
          groups_count: 0
        )
      end
    end
  end

  it 'counts unread conversations across all account inboxes for admins' do
    create_unread_conversation(account: account, inbox: visible_inbox, labels: [label.title], team: visible_team)
    create_unread_conversation(account: account, inbox: hidden_inbox, labels: [label.title], team: visible_team)

    result = described_class.new(account: account, user: admin).perform

    expect(result).to eq(
      all_count: 2,
      inboxes: { visible_inbox.id.to_s => 1, hidden_inbox.id.to_s => 1 },
      labels: { label.id.to_s => 2 },
      teams: { visible_team.id.to_s => 2 },
      groups_count: 0
    )
  end

  it 'does not return zero counts or labels hidden from the sidebar' do
    create_unread_conversation(account: account, inbox: visible_inbox, labels: [hidden_label.title], team: visible_team)

    result = described_class.new(account: account, user: agent).perform

    expect(result).to eq(
      all_count: 1,
      inboxes: { visible_inbox.id.to_s => 1 },
      labels: {},
      teams: { visible_team.id.to_s => 1 },
      groups_count: 0
    )
  end

  describe 'WhatsApp groups' do
    def unread_group(inbox)
      create_unread_conversation(account: account, inbox: inbox).tap { |conversation| conversation.update!(group_chat: true) }
    end

    it 'counts them apart, out of the totals, inboxes, labels and teams' do
      create_unread_conversation(account: account, inbox: visible_inbox)
      unread_group(visible_inbox)
      unread_group(hidden_inbox)

      expect(described_class.new(account: account, user: agent).perform).to eq(
        all_count: 1, inboxes: { visible_inbox.id.to_s => 1 }, labels: {}, teams: {}, groups_count: 1
      )
      expect(described_class.new(account: account, user: admin).perform).to include(all_count: 1, groups_count: 2)
    end

    it 'stops counting a group once it is read' do
      unread_group(visible_inbox).update!(agent_last_seen_at: Time.current)

      expect(described_class.new(account: account, user: agent).perform[:groups_count]).to eq(0)
    end
  end

  describe 'a role that limits the conversations' do
    let(:colleague) { create(:user, account: account, role: :agent) }
    let(:bot) { create(:agent_bot, account: account) }

    before do
      create(:inbox_member, user: colleague, inbox: visible_inbox)
      unread(assignee: agent)
      unread(assignee: colleague)
      create(:conversation_participant, conversation: unread(assignee: colleague), user: agent)
      unread(assignee: nil)
      unread(assignee: nil).update!(assignee_agent_bot_id: bot.id)
    end

    it 'counts the ones the person takes part in' do
      give_role('conversation_participating_manage')

      expect(described_class.new(account: account, user: agent).perform).to eq(
        all_count: 2,
        inboxes: { visible_inbox.id.to_s => 2 },
        labels: { label.id.to_s => 2 },
        teams: { visible_team.id.to_s => 2 },
        groups_count: 0
      )
    end

    it 'counts the queue, with the ones the AI attends' do
      give_role('conversation_unassigned_manage')

      expect(described_class.new(account: account, user: agent).perform[:all_count]).to eq(4)
    end

    def unread(**attributes)
      create_unread_conversation(account: account, inbox: visible_inbox, labels: [label.title], team: visible_team, **attributes)
    end

    def give_role(permission)
      role = create(:custom_role, account: account, permissions: [permission])
      account.account_users.find_by(user: agent).update!(custom_role: role)
    end
  end

  it 'merges filtered counts when the filtered count feature is enabled' do
    account.enable_features!(:unread_count_for_filters)
    filtered_counter = instance_double(
      Conversations::UnreadCounts::FilteredCounter,
      perform: { mentions_count: 1, participating_count: 2, unattended_count: 3, folders: { '4' => 5 } }
    )
    allow(Conversations::UnreadCounts::FilteredCounter).to receive(:new).and_return(filtered_counter)

    result = described_class.new(account: account, user: agent).perform

    expect(result).to include(
      mentions_count: 1,
      participating_count: 2,
      unattended_count: 3,
      folders: { '4' => 5 }
    )
  end
end
