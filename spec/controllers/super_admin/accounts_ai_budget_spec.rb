require 'rails_helper'

RSpec.describe 'Super Admin account AI budget', type: :request do
  let(:super_admin) { create(:super_admin) }
  let(:account) { create(:account) }
  let(:path) { ai_budget_super_admin_account_path(account) }

  def save_budget(budget, threshold = '80')
    patch path, params: { ai_budget: { monthly_budget: budget, alert_threshold_percent: threshold } },
                headers: { 'HTTP_REFERER' => "/super_admin/accounts/#{account.id}" }
  end

  context 'when signed in as a super admin' do
    before { sign_in(super_admin, scope: :super_admin) }

    it 'shows the AI tab with the spend of this month and no budget' do
      create(:crm_ai_usage, account: account, cost_cents: 1_234)

      get "/super_admin/accounts/#{account.id}"

      expect(response).to have_http_status(:ok)
      body = response.body
      expect(body).to include('id="tab-ai"', 'id="panel-ai"', path, 'data-account-ai-budget="none"')
      expect(body).to include(I18n.t('super_admin.accounts.ai_budget.title'), I18n.t('super_admin.accounts.ai_budget.no_budget'))
      expect(body).to include('R$ 12.34')
      # Stacks on a phone and splits in two columns from sm up.
      expect(body).to include('grid grid-cols-1 gap-4 sm:grid-cols-2')
    end

    it 'creates the setting when missing, storing the budget in cents' do
      expect { save_budget('1.234,56', '70') }.to change(CrmAiSetting, :count).by(1)

      expect(response).to redirect_to("/super_admin/accounts/#{account.id}")
      expect(flash[:notice]).to eq(I18n.t('super_admin.accounts.ai_budget.saved'))
      expect(CrmAiSetting.find_by!(account: account)).to have_attributes(monthly_budget_cents: 123_456, alert_threshold_percent: 70)
    end

    it 'accepts a dot as the decimal separator and shows the saved values' do
      save_budget('150.00')

      expect(CrmAiSetting.find_by!(account: account).monthly_budget_cents).to eq(15_000)
      get "/super_admin/accounts/#{account.id}"
      expect(response.body).to include('data-account-ai-budget="set"', 'value="150.00"', 'R$ 150.00')
    end

    it 'keeps the other settings and clears the budget when left blank' do
      setting = create(:crm_ai_setting, :active, account: account, provider: 'openai', model: 'gpt-6-sol',
                                                 self_learning_enabled: true, threshold_alerted_at: 1.day.ago)

      save_budget('', '90')

      expect(setting.reload).to have_attributes(monthly_budget_cents: nil, alert_threshold_percent: 90, enabled: true,
                                                provider: 'openai', model: 'gpt-6-sol', self_learning_enabled: true,
                                                threshold_alerted_at: nil)
      expect(Crm::Ai::Budget.new(account).allowed?).to be(false)
    end

    it 'keeps the alert stamp when nothing changed' do
      stamp = 1.day.ago.change(usec: 0)
      setting = create(:crm_ai_setting, :active, account: account, threshold_alerted_at: stamp)

      save_budget('100,00', '80')

      expect(setting.reload.threshold_alerted_at).to eq(stamp)
    end

    it 'shows validation errors and saves nothing' do
      [['abc', '80', :budget_invalid], ['0', '80', :budget_invalid], ['10,999', '80', :budget_invalid],
       ['2000000', '80', :budget_invalid], ['100', '150', :threshold_invalid], ['100', '', :threshold_invalid]]
        .each do |budget, threshold, error|
        save_budget(budget, threshold)

        expect(response).to have_http_status(:redirect)
        expect(flash[:error]).to eq(I18n.t("crm_ai_settings.errors.#{error}"))
      end
      expect(CrmAiSetting.count).to eq(0)
    end

    it 'records the super admin as the author of the change' do
      save_budget('200')
      save_budget('250', '90')

      audits = Audited::Audit.where(auditable_type: 'CrmAiSetting').order(:id)
      expect(audits.map(&:action)).to eq(%w[create update])
      expect(audits.map(&:user)).to all(eq(super_admin))
      expect(audits.last).to have_attributes(associated: account,
                                             audited_changes: { 'monthly_budget_cents' => [20_000, 25_000],
                                                                'alert_threshold_percent' => [80, 90] })

      get "/super_admin/accounts/#{account.id}"
      expect(response.body).to include(super_admin.name)
    end
  end

  it 'is only for super admins' do
    admin = create(:user, account: account, role: :administrator)
    sign_in(admin, scope: :user)

    save_budget('100')

    expect(response).to have_http_status(:redirect)
    expect(response.location).not_to include("/super_admin/accounts/#{account.id}")
    expect(CrmAiSetting.count).to eq(0)
  end
end
