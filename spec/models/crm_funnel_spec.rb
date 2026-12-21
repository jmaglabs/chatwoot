require 'rails_helper'

RSpec.describe CrmFunnel do
  let(:account) { create(:account) }

  describe 'validations' do
    it 'requires a name' do
      funnel = build(:crm_funnel, account: account, name: '  ')

      expect(funnel).not_to be_valid
      expect(funnel.errors[:name]).to include(I18n.t('crm_funnels.errors.name_blank'))
    end

    it 'keeps names unique per account, ignoring case and extra spaces' do
      create(:crm_funnel, account: account, name: 'Vendas')

      duplicate = build(:crm_funnel, account: account, name: '  vendas ')
      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:name]).to include(I18n.t('crm_funnels.errors.name_taken'))
      expect(build(:crm_funnel, name: 'Vendas')).to be_valid
    end

    it 'only accepts the known templates' do
      expect(build(:crm_funnel, account: account, template: 'other')).not_to be_valid
      expect(build(:crm_funnel, account: account, template: nil)).to be_valid
    end

    it 'ships with every automation switched off' do
      funnel = create(:crm_funnel, account: account)

      expect(described_class::AUTOMATION_FLAGS.map { |flag| funnel.public_send(flag) }).to all(be(false))
    end
  end

  describe 'event routes' do
    let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
    let(:stage) { funnel.stages.second }

    it 'starts without routes' do
      expect(create(:crm_funnel, account: account).event_routes).to eq({})
    end

    it 'stores stage ids as integers and drops blank choices' do
      funnel.update!(event_routes: { 'customer_replied' => stage.id.to_s, :case_opened => stage.id, 'lead_received' => '' })

      expect(funnel.reload.event_routes).to eq('customer_replied' => stage.id, 'case_opened' => stage.id)
      expect(funnel.route_for(:customer_replied)).to eq(stage.id)
      expect(funnel.route_for('lead_received')).to be_nil
      expect(funnel.routes_to?(stage.id)).to be(true)
    end

    it 'treats nil as no routes' do
      funnel.update!(event_routes: { 'case_opened' => stage.id })
      funnel.update!(event_routes: nil)

      expect(funnel.reload.event_routes).to eq({})
    end

    it 'refuses unknown events' do
      funnel.event_routes = { 'message_deleted' => stage.id }

      expect(funnel).not_to be_valid
      expect(funnel.errors[:event_routes]).to include(I18n.t('crm_funnels.errors.route_event_invalid'))
    end

    it 'refuses values that are not a map' do
      funnel.event_routes = 'customer_replied'

      expect(funnel).not_to be_valid
      expect(funnel.errors[:event_routes]).to include(I18n.t('crm_funnels.errors.route_event_invalid'))
    end

    it 'refuses stages of other funnels and invalid ids' do
      other_stage = create(:crm_funnel, :with_stages, account: account).stages.first

      [other_stage.id, 0, 'abc', [stage.id]].each do |value|
        funnel.event_routes = { 'customer_replied' => value }

        expect(funnel).not_to be_valid
        expect(funnel.errors[:event_routes]).to include(I18n.t('crm_funnels.errors.route_stage_invalid'))
      end
    end

    it 'refuses stages of funnels from other accounts' do
      foreign_stage = create(:crm_funnel, :with_stages).stages.first
      funnel.event_routes = { 'case_opened' => foreign_stage.id }

      expect(funnel).not_to be_valid
    end
  end

  describe 'access helpers' do
    let(:funnel) { create(:crm_funnel, account: account) }
    let!(:admin) { create(:user, account: account, role: :administrator) }
    let(:member) { create(:user, account: account, role: :agent) }
    let(:outsider) { create(:user, account: account, role: :agent) }
    let(:other_account_user) { create(:user, account: create(:account), role: :administrator) }

    before { create(:crm_funnel_member, funnel: funnel, user: member) }

    it 'gives access to admins and members only' do
      expect(funnel.accessible_by?(admin)).to be(true)
      expect(funnel.accessible_by?(member)).to be(true)
      expect(funnel.accessible_by?(outsider)).to be(false)
      expect(funnel.accessible_by?(other_account_user)).to be(false)
    end

    it 'accepts admins and members as card owners when the funnel has members' do
      expect(funnel.assignable_user?(admin)).to be(true)
      expect(funnel.assignable_user?(member)).to be(true)
      expect(funnel.assignable_user?(outsider)).to be(false)
      expect(funnel.assignable_user?(other_account_user)).to be(false)
    end

    it 'accepts any account user when the funnel has no members' do
      empty_funnel = create(:crm_funnel, account: account)

      expect(empty_funnel.assignable_user?(outsider)).to be(true)
      expect(empty_funnel.assignable_user?(other_account_user)).to be(false)
    end

    it 'sends realtime events to admins and members only' do
      expect(funnel.realtime_tokens).to contain_exactly(admin.pubsub_token, member.pubsub_token)
    end

    it 'follows the role of each person' do
      closed = create(:custom_role, account: account, permissions: ['conversation_manage'])
      everywhere = create(:custom_role, account: account, permissions: %w[conversation_manage crm_view crm_all_funnels])
      member.account_users.first.update!(custom_role: closed)
      outsider.account_users.first.update!(custom_role: everywhere)

      expect(funnel.accessible_by?(member)).to be(false)
      expect(funnel.accessible_by?(outsider)).to be(true)
      expect(funnel.assignable_user?(member)).to be(false)
      expect(create(:crm_funnel, account: account).assignable_user?(member)).to be(false)
      expect(funnel.realtime_tokens).to contain_exactly(admin.pubsub_token, outsider.pubsub_token)
      expect(funnel.next_round_robin_assignee!).to be_nil
    end
  end

  describe '#next_round_robin_assignee!' do
    let(:funnel) { create(:crm_funnel, account: account) }

    it 'returns nil without members' do
      expect(funnel.next_round_robin_assignee!).to be_nil
    end

    it 'cycles through the members in a stable order and remembers the last one' do
      users = create_list(:user, 3, account: account).sort_by(&:id)
      users.reverse_each { |user| create(:crm_funnel_member, funnel: funnel, user: user) }

      picked = Array.new(4) { funnel.next_round_robin_assignee! }

      expect(picked).to eq([users[0], users[1], users[2], users[0]])
      expect(funnel.reload.last_assigned_user).to eq(users[0])
    end
  end

  describe 'stage helpers' do
    let(:funnel) { create(:crm_funnel, :with_stages, account: account) }

    it 'finds the first open, won and lost stages' do
      expect(funnel.first_open_stage.name).to eq('Novo')
      expect(funnel.won_stage.name).to eq('Ganho')
      expect(funnel.lost_stage.name).to eq('Perdido')
    end
  end

  describe 'deletion' do
    it 'removes stages, members, inboxes, cards and their history' do
      funnel = create(:crm_funnel, :with_stages, account: account)
      create(:crm_funnel_member, funnel: funnel)
      create(:crm_funnel_inbox, funnel: funnel)
      create(:crm_task, funnel: funnel, stage: funnel.stages.first)

      expect { funnel.destroy! }.to change(CrmFunnelStage, :count).by(-4)
                                                                  .and change(CrmTask, :count).by(-1)
                                                                  .and change(CrmTaskStageChange, :count).by(-1)
                                                                  .and change(CrmFunnelMember, :count).by(-1)
                                                                  .and change(CrmFunnelInbox, :count).by(-1)
    end
  end
end
