require 'rails_helper'

RSpec.describe CrmAiSetting do
  let(:account) { create(:account) }

  it 'starts on (no switch in the UI), with no budget and an 80% alert' do
    setting = described_class.for(account)

    expect(setting).to be_new_record
    expect(setting).to have_attributes(enabled: true, monthly_budget_cents: nil, alert_threshold_percent: 80,
                                       provider: nil, model: nil)
  end

  it 'returns the saved settings of the account' do
    saved = create(:crm_ai_setting, :active, account: account)
    create(:crm_ai_setting, :active)

    expect(described_class.for(account)).to eq(saved)
  end

  it 'allows one row per account' do
    create(:crm_ai_setting, account: account)

    expect(build(:crm_ai_setting, account: account)).not_to be_valid
  end

  it 'validates the budget' do
    [0, -1, 1.5, described_class::MAX_BUDGET_CENTS + 1].each do |value|
      setting = build(:crm_ai_setting, monthly_budget_cents: value)
      expect(setting).not_to be_valid
      expect(setting.errors[:monthly_budget_cents]).to include(I18n.t('crm_ai_settings.errors.budget_invalid'))
    end
    expect(build(:crm_ai_setting, monthly_budget_cents: nil)).to be_valid
    expect(build(:crm_ai_setting, monthly_budget_cents: 15_000)).to be_valid
  end

  it 'keeps the alert threshold between 1 and 100' do
    expect(build(:crm_ai_setting, alert_threshold_percent: 0)).not_to be_valid
    expect(build(:crm_ai_setting, alert_threshold_percent: 101)).not_to be_valid
    expect(build(:crm_ai_setting, alert_threshold_percent: nil)).not_to be_valid
    expect(build(:crm_ai_setting, alert_threshold_percent: 100)).to be_valid
  end

  it 'normalizes and validates provider and model' do
    setting = build(:crm_ai_setting, provider: ' Anthropic ', model: ' claude-sonnet-5 ')
    expect(setting).to be_valid
    expect(setting).to have_attributes(provider: 'anthropic', model: 'claude-sonnet-5')

    blank = build(:crm_ai_setting, provider: '', model: ' ')
    expect(blank).to be_valid
    expect(blank).to have_attributes(provider: nil, model: nil)

    expect(build(:crm_ai_setting, provider: 'custom')).not_to be_valid
    expect(build(:crm_ai_setting, model: 'bad model!')).not_to be_valid
  end

  it 'is removed with its account' do
    create(:crm_ai_setting, account: account)

    expect { account.destroy! }.to change(described_class, :count).by(-1)
  end
end
