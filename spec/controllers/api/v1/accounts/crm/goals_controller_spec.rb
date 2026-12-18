require 'rails_helper'

RSpec.describe 'CRM goals API', type: :request do
  include_context 'with crm funnel users'

  let(:goals_path) { "#{crm_path}/goals" }
  # A funnel without members: anyone of the account can own its cards.
  let(:open_funnel) { create(:crm_funnel, :with_stages, account: account) }

  def won_card(assignee:, value_cents: nil, on: funnel)
    task = create(:crm_task, funnel: on, stage: on.stages.find_by(kind: :won), assignee: assignee, value_cents: value_cents)
    task.update_columns(closed_at: Time.utc(2026, 12, 10, 15)) # rubocop:disable Rails/SkipsModelValidations
  end

  describe 'POST goals' do
    it 'lets administrators create seller and team goals, recorded in the audit log' do
      post goals_path, params: { month: '2026-12', metric: 'won_value', target: 5_000_000, user_id: member.id, funnel_id: funnel.id },
                       headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:created)
      goal = CrmGoal.last
      expect(goal).to have_attributes(account_id: account.id, user_id: member.id, funnel_id: funnel.id, metric: 'won_value',
                                      target: 5_000_000, period_start: Date.new(2026, 12, 1), created_by_id: admin.id)
      expect(response.parsed_body).to include('month' => '2026-12', 'user_id' => member.id)
      expect(Audited::Audit.where(auditable: goal, associated: account, user: admin).count).to eq(1)

      post goals_path, params: { month: '2026-12', metric: 'won_count', target: 30 }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:created)
      expect(CrmGoal.last).to have_attributes(user_id: nil, funnel_id: nil)
    end

    it 'explains invalid goals' do
      headers = admin.create_new_auth_token

      post goals_path, params: { month: '2026-12', metric: 'commission', target: 1 }, headers: headers, as: :json
      expect(response.parsed_body['message']).to eq(I18n.t('crm_goals.errors.metric_invalid'))

      post goals_path, params: { month: 'dezembro', metric: 'won_count', target: 1 }, headers: headers, as: :json
      expect(response.parsed_body['message']).to eq(I18n.t('crm_goals.errors.month_invalid'))

      post goals_path, params: { month: '2026-12', metric: 'won_count', target: 'dez' }, headers: headers, as: :json
      expect(response.parsed_body['message']).to eq(I18n.t('crm_goals.errors.target_invalid'))

      post goals_path, params: { month: '2026-12', metric: 'won_count', target: 1, user_id: other_admin.id }, headers: headers, as: :json
      expect(response.parsed_body['message']).to eq(I18n.t('crm_goals.errors.user_not_in_account'))
      expect(CrmGoal.count).to eq(0)
    end

    it 'answers 422, not 500, when the same goal is saved twice at once' do
      allow_any_instance_of(CrmGoal).to receive(:save!).and_raise(ActiveRecord::RecordNotUnique) # rubocop:disable RSpec/AnyInstance

      post goals_path, params: { month: '2026-12', metric: 'won_count', target: 30 }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq(CrmGoal.error_text(:goal_taken))
    end

    it 'is not allowed for agents, other accounts and anonymous users' do
      params = { month: '2026-12', metric: 'won_count', target: 5 }

      post goals_path, params: params, headers: member.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      post goals_path, params: params, headers: other_admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      post goals_path, params: params, as: :json
      expect(response).to have_http_status(:unauthorized)
      expect(CrmGoal.count).to eq(0)
    end

    it 'does not accept a funnel of another account' do
      other_funnel = create(:crm_funnel, account: other_admin.accounts.first)

      post goals_path, params: { month: '2026-12', metric: 'won_count', target: 5, funnel_id: other_funnel.id },
                       headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
      expect(CrmGoal.count).to eq(0)
    end
  end

  describe 'PATCH and DELETE goals/:id' do
    let!(:goal) { create(:crm_goal, account: account, user: member, target: 10) }

    it 'lets administrators edit and delete' do
      patch "#{goals_path}/#{goal.id}", params: { target: 12 }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
      expect(goal.reload.target).to eq(12)

      delete "#{goals_path}/#{goal.id}", headers: admin.create_new_auth_token
      expect(response).to have_http_status(:ok)
      expect(CrmGoal.exists?(goal.id)).to be(false)
      expect(Audited::Audit.where(auditable_type: 'CrmGoal', auditable_id: goal.id).pluck(:action)).to eq(%w[create update destroy])
    end

    it 'is not allowed for agents and is hidden from other accounts' do
      patch "#{goals_path}/#{goal.id}", params: { target: 99 }, headers: member.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      other_goal = create(:crm_goal, account: other_admin.accounts.first)
      delete "#{goals_path}/#{other_goal.id}", headers: admin.create_new_auth_token
      expect(response).to have_http_status(:not_found)
      expect(goal.reload.target).to eq(10)
      expect(CrmGoal.exists?(other_goal.id)).to be(true)
    end
  end

  describe 'GET goals' do
    before do
      create(:crm_goal, account: account, user: member, target: 4)
      create(:crm_goal, account: account, user: outsider, target: 6)
      create(:crm_goal, account: account, target: 20)
    end

    it 'lists every goal of the month for administrators' do
      get goals_path, params: { month: '2026-12' }, headers: admin.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['goals'].pluck('target')).to eq([4, 6, 20])
    end

    it 'shows agents only their own goals and the team goals' do
      get goals_path, params: { month: '2026-12' }, headers: member.create_new_auth_token

      expect(response.parsed_body['goals'].pluck('target')).to eq([4, 20])
    end
  end

  describe 'GET goals/progress' do
    before do
      won_card(assignee: member, value_cents: 300_000)
      won_card(assignee: outsider, value_cents: 100_000, on: open_funnel)
      create(:crm_goal, account: account, user: member, target: 2)
    end

    it 'gives administrators every seller and the team total' do
      get "#{goals_path}/progress", params: { month: '2026-12' }, headers: admin.create_new_auth_token

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body['sellers'].map { |row| row['user']['id'] }).to contain_exactly(member.id, outsider.id)
      expect(body['team']).to include('won_count' => 2, 'won_value_cents' => 400_000)
    end

    it 'gives agents only their own row and the team total' do
      get "#{goals_path}/progress", params: { month: '2026-12' }, headers: member.create_new_auth_token

      body = response.parsed_body
      expect(body['sellers'].size).to eq(1)
      expect(body['sellers'].first).to include('won_count' => 1, 'won_value_cents' => 300_000)
      expect(body['sellers'].first['goals']['won_count']).to include('target' => 2, 'percent' => 50)
      # Only the funnels the agent is a member of: the win in open_funnel stays out.
      expect(body['team']['won_count']).to eq(1)
    end

    it 'limits the team total of an agent to the funnels they can see; administrators see all' do
      private_funnel = create(:crm_funnel, :with_stages, account: account)
      create(:crm_funnel_member, funnel: private_funnel, user: outsider)
      won_card(assignee: outsider, value_cents: 900_000, on: private_funnel)

      get "#{goals_path}/progress", params: { month: '2026-12' }, headers: member.create_new_auth_token
      expect(response.parsed_body['team']).to include('won_count' => 1, 'won_value_cents' => 300_000)

      get "#{goals_path}/progress", params: { month: '2026-12' }, headers: outsider.create_new_auth_token
      expect(response.parsed_body['team']).to include('won_count' => 1, 'won_value_cents' => 900_000)

      get "#{goals_path}/progress", params: { month: '2026-12' }, headers: admin.create_new_auth_token
      expect(response.parsed_body['team']).to include('won_count' => 3, 'won_value_cents' => 1_300_000)
    end

    it 'hides a funnel the agent is not a member of' do
      get "#{goals_path}/progress", params: { month: '2026-12', funnel_id: funnel.id }, headers: outsider.create_new_auth_token

      expect(response).to have_http_status(:not_found)
    end

    it 'refuses other accounts and anonymous users' do
      get "#{goals_path}/progress", headers: other_admin.create_new_auth_token
      expect(response).to have_http_status(:unauthorized)

      get "#{goals_path}/progress"
      expect(response).to have_http_status(:unauthorized)
    end
  end

  it 'answers 403 when the CRM module is off for the account' do
    account.disable_features!('crm_funnels')

    get "#{goals_path}/progress", headers: admin.create_new_auth_token
    expect(response).to have_http_status(:forbidden)
    expect(response.parsed_body['code']).to eq(AccountModules::DISABLED_CODE)

    post goals_path, params: { month: '2026-12', metric: 'won_count', target: 5 }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:forbidden)
    expect(CrmGoal.count).to eq(0)
  end
end
