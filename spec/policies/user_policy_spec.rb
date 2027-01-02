# frozen_string_literal: true

require 'rails_helper'

RSpec.describe UserPolicy, type: :policy do
  subject(:user_policy) { described_class }

  let(:account) { create(:account) }

  let(:administrator) { create(:user, :administrator, account: account) }
  let(:agent) { create(:user, account: account) }
  let(:user) { create(:user, account: account) }
  let(:administrator_context) { { user: administrator, account: account, account_user: account.account_users.first } }
  let(:agent_context) { { user: agent, account: account, account_user: account.account_users.first } }

  permissions :create?, :update?, :destroy? do
    context 'when administrator' do
      it { expect(user_policy).to permit(administrator_context, user) }
    end

    context 'when agent' do
      it { expect(user_policy).not_to permit(agent_context, user) }
    end
  end

  permissions :index? do
    context 'when administrator' do
      it { expect(user_policy).to permit(administrator_context, user) }
    end

    context 'when agent' do
      it { expect(user_policy).to permit(agent_context, user) }
    end

    # The people of the account are of every system: outside the Chat, the list is for who manages the teams.
    context 'when agent without the Chat' do
      let(:account_user) { agent.account_users.find_by(account: account) }
      let(:social_context) { { user: agent, account: account, account_user: account_user } }

      before { account_user.update!(systems: %w[social]) }

      it { expect(user_policy).not_to permit(social_context, user) }

      it 'permits who manages the teams' do
        account_user.update!(custom_role: create(:custom_role, account: account, permissions: %w[conversation_manage team_manage]))

        expect(user_policy).to permit(social_context, user)
      end
    end

    context 'when bot or integration, which is not a person of the account' do
      it { expect(user_policy).to permit({ user: agent, account: account, account_user: nil }, user) }
    end
  end
end
