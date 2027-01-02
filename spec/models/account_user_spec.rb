# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AccountUser do
  include ActiveJob::TestHelper

  let!(:account_user) { create(:account_user) }
  let!(:inbox) { create(:inbox, account: account_user.account) }

  describe 'notification_settings' do
    it 'gets created with the right default settings' do
      expect(account_user.user.notification_settings).not_to be_nil

      expect(account_user.user.notification_settings.first.email_conversation_creation?).to be(false)
      expect(account_user.user.notification_settings.first.email_conversation_assignment?).to be(true)
      expect(account_user.user.notification_settings.first).to have_attributes(
        email_support_case_opened?: true, email_support_case_stale?: true, push_support_case_opened?: true, push_support_case_stale?: true
      )
    end

    it 'keeps the setting when the user is removed and added back before the cleanup job runs' do
      user = account_user.user
      account = account_user.account
      account_user.destroy!
      create(:account_user, account: account, user: user)

      perform_enqueued_jobs(only: Agents::DestroyJob)

      expect(user.notification_settings.find_by(account_id: account.id)).to have_attributes(email_conversation_assignment?: true)
    end

    it 'enqueues the cleanup only after the removal is committed' do
      expect { account_user.destroy! }.to have_enqueued_job(Agents::DestroyJob).with(account_user.account, account_user.user)
    end
  end

  describe 'work preferences' do
    it 'allows turning off one of conversations or calls' do
      expect(account_user.update(accepts_calls: false)).to be(true)
    end

    it 'rejects turning off both conversations and calls' do
      expect(account_user.update(accepts_conversations: false, accepts_calls: false)).to be(false)
      expect(account_user.errors[:base]).to include('Receive conversations or Receive voice calls must stay on')
    end
  end

  describe 'permissions' do
    it 'returns the right permissions' do
      expect(account_user.permissions).to eq(['agent'])
    end

    it 'returns the right permissions for administrator' do
      account_user.administrator!
      expect(account_user.permissions).to eq(['administrator'])
    end
  end

  describe 'destroy call agent::destroy service' do
    it 'gets created with the right default settings' do
      create(:conversation, account: account_user.account, assignee: account_user.user, inbox: inbox)
      user = account_user.user

      expect(user.assigned_conversations.count).to eq(1)

      perform_enqueued_jobs do
        account_user.destroy!
      end

      expect(user.assigned_conversations.count).to eq(0)
    end
  end

  describe 'personal canned responses' do
    it 'removes the personal canned responses of the user from the account the user leaves' do
      user = account_user.user
      shared_response = create(:canned_response, account: account_user.account, created_by: user)
      create(:canned_response, account: account_user.account, visibility: :personal, created_by: user)
      response_in_other_account = create(:canned_response, visibility: :personal, created_by: user)

      account_user.destroy!

      expect(CannedResponse.all).to contain_exactly(shared_response, response_in_other_account)
    end

    it 'can still be removed once its account is deleted' do
      Account.where(id: account_user.account_id).delete_all

      described_class.find(account_user.id).destroy!

      expect(described_class.exists?(account_user.id)).to be(false)
    end
  end

  describe '.allowed' do
    let(:account) { create(:account) }
    let!(:admin) { create(:user, account: account, role: :administrator).account_users.first }
    let!(:agent) { create(:user, account: account, role: :agent).account_users.first }
    let!(:with_role) do
      custom_role = create(:custom_role, account: account, permissions: %w[conversation_manage report_manage])
      create(:user, account: account, role: :agent).account_users.first.tap { |item| item.update!(custom_role: custom_role) }
    end

    it 'gives the same people as allowed?' do
      expect(account.account_users.allowed('crm_view')).to contain_exactly(admin, agent)
      expect(account.account_users.allowed('report_manage')).to contain_exactly(admin, with_role)
      CustomRole::PERMISSIONS.each do |permission|
        people = account.account_users.select { |item| item.allowed?(permission) }
        expect(account.account_users.allowed(permission)).to match_array(people)
      end
    end
  end

  describe 'systems' do
    let(:account) { create(:account) }
    let!(:admin) { create(:user, account: account, role: :administrator).account_users.first }
    let!(:agent) { create(:user, account: account, role: :agent).account_users.first }
    let!(:social_only) do
      create(:user, account: account, role: :agent).account_users.first.tap { |item| item.update!(systems: %w[social]) }
    end

    it 'gives every system to who is added without a choice' do
      expect(agent.reload.systems).to eq(%w[chat social])
      expect(agent.open_systems).to eq(%w[chat social])
    end

    it 'keeps only the systems it knows, in the order of the product' do
      agent.update!(systems: %w[social other chat social])

      expect(agent.reload.systems).to eq(%w[chat social])
    end

    it 'asks for at least one system' do
      expect(agent.update(systems: [])).to be(false)
      expect(agent.errors[:base]).to eq(['Choose at least one system for this person.'])
      expect(agent.update(systems: %w[other])).to be(false)
      expect(agent.reload.systems).to eq(%w[chat social])
    end

    it 'always gives every system to an administrator' do
      admin.update!(systems: %w[social])
      expect(admin.reload.systems).to eq(%w[chat social])

      social_only.update!(role: :administrator)
      expect(social_only.reload).to have_attributes(systems: %w[chat social], open_systems: %w[chat social])
      expect(social_only.system?('chat')).to be(true)
    end

    it 'leaves with who stops being an administrator what was chosen for them, or everything' do
      admin.update!(role: :agent)
      expect(admin.reload.systems).to eq(%w[chat social])

      admin.update!(role: :administrator)
      admin.update!(role: :agent, systems: %w[social])
      expect(admin.reload).to have_attributes(systems: %w[social], open_systems: %w[social])
    end

    it 'tells the systems of a person' do
      expect(social_only.system?(:social)).to be(true)
      expect(social_only.system?('chat')).to be(false)
      expect(social_only.open_systems).to eq(%w[social])
    end

    it 'lists the people without a system by the same rule of system?' do
      AccountSystems::NAMES.each do |name|
        people = account.account_users.reject { |item| item.system?(name) }
        expect(account.account_users.without_system(name)).to match_array(people)
      end
      expect(account.account_users.without_system('chat')).to contain_exactly(social_only)
      expect(account.account_users.without_system('social')).to be_empty
    end

    describe 'a system the installation may not have (short links)' do
      def with_links(&)
        with_modified_env(SHORT_LINKS_DOMAIN: 'go.example.com', &)
      end

      def without_links(&)
        with_modified_env(SHORT_LINKS_DOMAIN: nil, &)
      end

      it 'is of nobody while the installation has no address for the links' do
        without_links do
          expect(admin).to have_attributes(open_systems: %w[chat social], systems: %w[chat social])
          expect(admin.system?('links')).to be(false)
          expect(account.account_users.without_system('links')).to contain_exactly(admin, agent, social_only)
        end
      end

      it 'is of every administrator, and of who an administrator gives it to' do
        with_links do
          expect(admin.open_systems).to eq(%w[chat social links])
          expect(admin.system?(:links)).to be(true)
          expect(agent.open_systems).to eq(%w[chat social])

          agent.update!(systems: %w[links chat])
          expect(agent.reload).to have_attributes(systems: %w[chat links], open_systems: %w[chat links])
          expect(agent.system?('links')).to be(true)
          expect(account.account_users.without_system('links')).to contain_exactly(social_only)
        end
      end

      it 'cannot be given where the installation does not have it' do
        without_links do
          agent.update!(systems: %w[chat links])
          expect(agent.reload.systems).to eq(%w[chat])

          expect(agent.update(systems: %w[links])).to be(false)
          expect(agent.errors[:base]).to eq(['Choose at least one system for this person.'])
        end
      end

      it 'stays with who had it while the installation is without the address, whatever else changes' do
        with_links { agent.update!(systems: %w[chat links]) }

        without_links do
          expect(agent.reload.open_systems).to eq(%w[chat])

          agent.update!(systems: %w[social])
          expect(agent.reload).to have_attributes(systems: %w[social links], open_systems: %w[social])
          expect(agent.update(systems: [])).to be(false)
        end
        with_links { expect(agent.reload.open_systems).to eq(%w[social links]) }
      end

      it 'leaves who had only that one without any system, and still valid, when the address goes away' do
        with_links { agent.update!(systems: %w[links]) }

        without_links do
          expect(agent.reload.open_systems).to eq([])
          expect(agent.system?('chat')).to be(false)
          expect(agent.update(availability: :busy)).to be(true)
          expect(agent.reload.systems).to eq(%w[links])

          agent.update!(systems: %w[chat])
          expect(agent.reload).to have_attributes(systems: %w[chat links], open_systems: %w[chat])
        end
      end

      it 'stays with who leaves the administration, when the installation had it as they got that role' do
        with_links do
          social_only.update!(role: :administrator)
          expect(social_only.reload.systems).to eq(%w[chat social links])

          social_only.update!(role: :agent)
          expect(social_only.reload).to have_attributes(systems: %w[chat social links], open_systems: %w[chat social links])
        end
      end

      it 'does not stay with who was already an administrator before the installation had it, unless it is chosen' do
        with_links do
          expect(admin.system?('links')).to be(true)
          admin.update!(availability: :busy)
          expect(admin.reload.systems).to eq(%w[chat social])

          admin.update!(role: :agent)
          expect(admin.reload.open_systems).to eq(%w[chat social])

          admin.update!(role: :administrator)
          admin.update!(role: :agent, systems: %w[chat links])
          expect(admin.reload.systems).to eq(%w[chat links])
        end
      end

      it 'does not enter the list of who becomes an administrator where the installation does not have it' do
        without_links do
          expect { agent.update!(role: :administrator) }.not_to(change { agent.reload.systems })
          social_only.update!(role: :administrator)
          expect(social_only.reload.systems).to eq(%w[chat social])
        end
      end

      it 'is kept by who had it and becomes an administrator while the installation is without the address' do
        with_links { agent.update!(systems: %w[chat links]) }
        without_links { agent.update!(role: :administrator) }

        expect(agent.reload.systems).to eq(%w[chat social links])
      end

      it 'is not in the list of a new person unless it is given' do
        with_links do
          expect(create(:user, account: account, role: :agent).account_users.first.systems).to eq(%w[chat social])
          expect(create(:account_user, account: account, systems: %w[links]).systems).to eq(%w[links])
        end
      end
    end

    it 'restarts the cable of the person and reloads their screens when the systems change' do
      expect { agent.update!(systems: %w[chat]) }
        .to have_broadcasted_to(RoomChannel.account_user_stream(account.id, agent.user_id))
        .with(event: 'account_user.access_changed', data: { account_id: account.id })
    end

    it 'leaves the cable alone while the systems stay the same' do
      expect { agent.update!(systems: %w[social chat], availability: :busy) }
        .not_to have_broadcasted_to(RoomChannel.account_user_stream(account.id, agent.user_id))
    end

    it 'records the change in the audit log' do
      expect { agent.update!(systems: %w[social]) }.to change { agent.audits.count }.by(1)
      expect(agent.audits.last.audited_changes).to eq('systems' => [%w[chat social], %w[social]])
    end
  end

  describe 'live update streams' do
    it 'notifies the open streams of the user when removed from the account' do
      expect { account_user.destroy! }
        .to have_broadcasted_to(RoomChannel.account_user_stream(account_user.account_id, account_user.user_id))
    end
  end

  describe 'filtered unread count invalidation' do
    let(:account) { create(:account) }
    let(:user) { create(:user) }
    let(:invalidator) { instance_double(Conversations::UnreadCounts::FilteredCountInvalidator, user_visibility_changed!: true) }

    before do
      allow(Conversations::UnreadCounts::FilteredCountInvalidator).to receive(:new).and_return(invalidator)
      allow(Rails.configuration.dispatcher).to receive(:dispatch)
    end

    it 'invalidates filtered counts when the user is added to an account' do
      create(:account_user, account: account, user: user)

      expect(invalidator).to have_received(:user_visibility_changed!).with(user_id: user.id)
    end

    it 'invalidates filtered counts when the user role changes' do
      account_user = create(:account_user, account: account, user: user)

      account_user.update!(role: :administrator)

      expect(invalidator).to have_received(:user_visibility_changed!).with(user_id: user.id).twice
      expect(Rails.configuration.dispatcher).to have_received(:dispatch).with(
        'account.cache_invalidated',
        kind_of(Time),
        account: account,
        cache_keys: account.cache_keys
      )
    end

    it 'invalidates filtered counts when the user is removed from an account' do
      account_user = create(:account_user, account: account, user: user)

      account_user.destroy!

      expect(invalidator).to have_received(:user_visibility_changed!).with(user_id: user.id).twice
    end
  end
end
