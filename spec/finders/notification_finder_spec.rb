require 'rails_helper'

RSpec.describe NotificationFinder do
  let!(:account) { create(:account) }
  let!(:user) { create(:user, account: account) }
  let(:notification_finder) { described_class.new(user, account, params) }

  before do
    create(:notification, :snoozed, account: account, user: user)
    create_list(:notification, 2, :read, account: account, user: user)
    create_list(:notification, 3, account: account, user: user)
  end

  describe '#notifications' do
    subject { notification_finder.notifications }

    context 'with default params (empty)' do
      let(:params) { {} }

      it 'returns all unread and unsnoozed notifications, ordered by last activity' do
        expect(subject.size).to eq(3)
        expect(subject).to match_array(subject.sort_by(&:last_activity_at).reverse)
      end
    end

    context 'with params including read and snoozed statuses' do
      let(:params) { { includes: %w[read snoozed] } }

      it 'returns all notifications, including read and snoozed' do
        expect(subject.size).to eq(6)
      end
    end

    context 'with params including only read status' do
      let(:params) { { includes: ['read'] } }

      it 'returns all notifications expect the snoozed' do
        expect(subject.size).to eq(5)
      end
    end

    context 'with params including only snoozed status' do
      let(:params) { { includes: ['snoozed'] } }

      it 'rreturns all notifications only expect the read' do
        expect(subject.size).to eq(4)
      end
    end

    context 'with ascending sort order' do
      let(:params) { { sort_order: :asc } }

      it 'returns notifications in ascending order by last activity' do
        expect(subject.first.last_activity_at).to be < subject.last.last_activity_at
      end
    end
  end

  describe 'counts' do
    subject { notification_finder }

    context 'without specific filters' do
      let(:params) { {} }

      it 'correctly reports unread and total counts' do
        expect(subject.unread_count).to eq(3)
        expect(subject.count).to eq(3)
      end

      it 'counts unread notifications whatever tab is open' do
        filtered = described_class.new(user, account, { includes: ['read'], reasons: ['mention'] })

        expect(filtered.count).to eq(0)
        expect(filtered.unread_count).to eq(3)
      end
    end

    context 'with filters applied' do
      let(:params) { { includes: %w[read snoozed] } }

      it 'adjusts counts based on included statuses' do
        expect(subject.unread_count).to eq(4) # 3 unread + 1 snoozed (which is unread)
        expect(subject.count).to eq(6) # all notifications including read and snoozed
      end
    end
  end

  describe '#accessible_conversation_ids' do
    let(:params) { {} }
    let(:inbox) { create(:inbox, account: account) }
    let(:inbox_conversation) { create(:conversation, account: account, inbox: inbox) }
    let(:other_conversation) { create(:conversation, account: account, inbox: create(:inbox, account: account)) }
    let(:conversation_ids) { [inbox_conversation.id, other_conversation.id] }

    before { create(:inbox_member, user: user, inbox: inbox) }

    it 'returns only the conversations in inboxes the user is a member of' do
      expect(notification_finder.accessible_conversation_ids(conversation_ids)).to contain_exactly(inbox_conversation.id)
      expect(notification_finder.conversation_accessible?(inbox_conversation.id)).to be(true)
      expect(notification_finder.conversation_accessible?(other_conversation.id)).to be(false)
    end

    it 'drops conversations once the user is removed from the inbox' do
      inbox.inbox_members.find_by(user: user).destroy!

      expect(notification_finder.accessible_conversation_ids(conversation_ids)).to be_empty
    end

    it 'includes conversations reachable through a team the user belongs to' do
      team = create(:team, account: account)
      create(:team_member, team: team, user: user)
      other_conversation.update!(team: team)

      expect(notification_finder.accessible_conversation_ids(conversation_ids)).to match_array(conversation_ids)
    end

    it 'returns every conversation for an administrator' do
      account.account_users.find_by(user: user).update!(role: :administrator)

      expect(notification_finder.accessible_conversation_ids(conversation_ids)).to match_array(conversation_ids)
    end

    it 'keeps notifications for conversations the user cannot access in the list and counts' do
      create(:notification, account: account, user: user, primary_actor: other_conversation)

      expect(notification_finder.notifications.map(&:primary_actor_id)).to include(other_conversation.id)
      expect(notification_finder.unread_count).to eq(4)
      expect(notification_finder.count).to eq(4)
    end
  end

  describe 'Caixa de Entrada filters' do
    let(:params) { {} }
    let(:email_inbox) { create(:inbox, account: account, channel: create(:channel_email, account: account)) }
    let(:chat_inbox) { create(:inbox, account: account) }
    let(:email_conversation) { create(:conversation, account: account, inbox: email_inbox) }
    let(:chat_conversation) { create(:conversation, account: account, inbox: chat_inbox, assignee: user) }
    let!(:email_notification) do
      create(:notification, account: account, user: user, primary_actor: email_conversation, notification_type: :conversation_assignment)
    end
    let!(:mention_notification) do
      create(:notification, account: account, user: user, primary_actor: chat_conversation, notification_type: :conversation_mention)
    end

    def ids_for(filter_params)
      described_class.new(user, account, filter_params).notifications.map(&:id)
    end

    it 'splits emails from the other conversations' do
      expect(ids_for(channel: 'email')).to contain_exactly(email_notification.id)
      expect(ids_for(channel: 'conversation')).to include(mention_notification.id)
      expect(ids_for(channel: 'conversation')).not_to include(email_notification.id)
    end

    it 'ignores an unknown channel' do
      expect(ids_for(channel: 'fax').size).to eq(5)
    end

    it 'filters by inbox of the account only' do
      expect(ids_for(inbox_id: chat_inbox.id)).to contain_exactly(mention_notification.id)
      expect(ids_for(inbox_id: create(:inbox).id)).to be_empty
    end

    it 'filters by reason' do
      expect(ids_for(reasons: ['mention'])).to contain_exactly(mention_notification.id)
      expect(ids_for(reasons: ['assignment'])).not_to include(mention_notification.id)
      expect(ids_for(reasons: %w[mention assignment]).size).to eq(5)
      expect(ids_for(reasons: ['unknown']).size).to eq(5)
    end

    it 'finds conversations the AI passed to a person' do
      CrmAiHandoff.create!(account: account, conversation: email_conversation, reason: 'requested_by_ai')
      released = create(:conversation, account: account, inbox: chat_inbox)
      create(:notification, account: account, user: user, primary_actor: released)
      CrmAiHandoff.create!(account: account, conversation: released, reason: 'requested_by_ai', status: 'released')

      expect(ids_for(reasons: ['ai_handoff'])).to contain_exactly(email_notification.id)
      expect(ids_for(reasons: %w[ai_handoff mention])).to contain_exactly(email_notification.id, mention_notification.id)
    end

    it 'counts a case the AI opened until someone takes it' do
      item = SupportCase.create!(conversation: email_conversation, title: 'Check the order', details: 'The customer needs the invoice')
      other_account_case = create(:conversation)
      SupportCase.create!(conversation: other_account_case, title: 'Elsewhere', details: 'Another account')

      expect(ids_for(reasons: ['ai_handoff'])).to contain_exactly(email_notification.id)

      item.acknowledge!(user)
      expect(ids_for(reasons: ['ai_handoff'])).to be_empty
    end

    it 'finds open conversations waiting for a reply' do
      Conversation.where(account_id: account.id).update_all(waiting_since: nil) # rubocop:disable Rails/SkipsModelValidations
      chat_conversation.update_columns(waiting_since: 2.hours.ago) # rubocop:disable Rails/SkipsModelValidations
      email_conversation.update_columns(waiting_since: 1.hour.ago, status: Conversation.statuses[:resolved]) # rubocop:disable Rails/SkipsModelValidations

      expect(ids_for(reasons: ['waiting'])).to contain_exactly(mention_notification.id)
    end

    it 'finds the pending ones too when new conversations are born pending' do
      chat_conversation.update_columns(waiting_since: 2.hours.ago, status: Conversation.statuses[:pending]) # rubocop:disable Rails/SkipsModelValidations
      email_conversation.update_columns(waiting_since: nil, status: Conversation.statuses[:pending]) # rubocop:disable Rails/SkipsModelValidations
      expect(ids_for(reasons: ['waiting'])).not_to include(mention_notification.id)

      account.update!(new_conversations_pending: true)
      expect(ids_for(reasons: ['waiting'])).to include(mention_notification.id)
      expect(ids_for(reasons: ['waiting'])).not_to include(email_notification.id)
    end

    it 'finds conversations with a follow-up step due today in the time zone of the user' do
      travel_to Time.utc(2026, 12, 17, 23, 30) do
        flow = create(:crm_followup_flow, account: account)
        create(:crm_followup_run, flow: flow, conversation: chat_conversation, status: :waiting, wake_at: Time.utc(2026, 12, 18, 1))
        create(:crm_followup_run, flow: flow, conversation: email_conversation, status: :completed, wake_at: Time.utc(2026, 12, 17, 22))

        expect(ids_for(reasons: ['followup_today'])).to be_empty
        expect(ids_for(reasons: ['followup_today'], timezone: 'America/Sao_Paulo')).to contain_exactly(mention_notification.id)
      end
    end

    it 'lists the conversations behind the filtered notifications' do
      create(:notification, account: account, user: user, primary_actor: chat_conversation)

      expect(described_class.new(user, account, channel: 'conversation', inbox_id: chat_inbox.id).conversation_ids)
        .to contain_exactly(chat_conversation.id)
    end

    it 'keeps only conversations assigned to the user' do
      expect(ids_for(assigned_to_me: 'true')).to contain_exactly(mention_notification.id)
    end

    it 'also keeps conversations the user answers in Também atendem' do
      colleague = create(:user, account: account)
      create(:inbox_member, user: colleague, inbox: email_inbox)
      create(:inbox_member, user: user, inbox: email_inbox)
      email_conversation.update!(assignee: colleague)
      email_conversation.conversation_co_assignees.create!(user: user)

      expect(ids_for(assigned_to_me: 'true')).to contain_exactly(mention_notification.id, email_notification.id)
    end

    it 'combines the filters with the read status' do
      email_notification.update!(read_at: Time.current)

      expect(ids_for(channel: 'email')).to be_empty
      expect(ids_for(channel: 'email', includes: ['read'])).to contain_exactly(email_notification.id)
    end
  end
end
