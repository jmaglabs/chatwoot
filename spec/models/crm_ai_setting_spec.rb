require 'rails_helper'

RSpec.describe CrmAiSetting do
  include_context 'with CRM AI account key encryption'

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

  describe 'AI without an agent' do
    let(:setting) { create(:crm_ai_setting, account: account) }

    it 'needs a provider with a key in this account and one of its models' do
      create(:crm_ai_provider_key, provider: 'anthropic')
      setting.assign_attributes(agentless_provider: ' Anthropic ', agentless_model: ' claude-haiku-4-5 ')
      expect(setting).not_to be_valid
      expect(setting.errors[:agentless_provider]).to eq([I18n.t('crm_ai_settings.errors.provider_without_key')])

      create(:crm_ai_provider_key, account: account, provider: 'anthropic')
      expect(setting).to be_valid
      expect(setting).to have_attributes(agentless_provider: 'anthropic', agentless_model: 'claude-haiku-4-5')

      setting.agentless_model = ''
      expect(setting).not_to be_valid
      setting.agentless_model = 'gpt-6-luna'
      expect(setting).not_to be_valid
    end

    it 'is turned off by clearing the provider' do
      create(:crm_ai_provider_key, account: account)
      setting.update!(agentless_provider: 'openai', agentless_model: 'gpt-6-luna')

      setting.update!(agentless_provider: '')
      expect(setting.reload).to have_attributes(agentless_provider: nil, agentless_model: nil)
    end

    it 'keeps the choice when the key is removed and still saves the rest' do
      key = create(:crm_ai_provider_key, account: account)
      setting.update!(agentless_provider: 'openai', agentless_model: 'gpt-6-luna')
      key.destroy!

      setting.reload.update!(monthly_budget_cents: 5_000)
      expect(setting.reload).to have_attributes(agentless_provider: 'openai', monthly_budget_cents: 5_000)
    end
  end

  it 'is removed with its account' do
    create(:crm_ai_setting, account: account)

    expect { account.destroy! }.to change(described_class, :count).by(-1)
  end

  it 'reads the budget typed in reais as cents' do
    { '150' => 15_000, '150,5' => 15_050, '150.00' => 15_000, '1.234,56' => 123_456, '1234.56' => 123_456,
      'R$ 1.500,00' => 150_000, '1.500' => :invalid, "R$\u00a0150,00" => 15_000, '1.234.567' => 123_456_700, '' => nil, '  ' => nil, nil => nil,
      'abc' => :invalid, '10,999' => :invalid, '-5' => :invalid, '1,234,56' => :invalid }.each do |text, cents|
      expect(described_class.cents_from_input(text)).to eq(cents), "#{text.inspect} -> #{cents.inspect}"
    end
  end

  it 'lets the alert fire again this month only when the budget or the alert changes' do
    setting = create(:crm_ai_setting, :active, account: account, threshold_alerted_at: 1.day.ago)

    setting.assign_budget(10_000, 80)
    expect(setting.threshold_alerted_at).to be_present

    setting.assign_budget(20_000, 80)
    expect(setting.threshold_alerted_at).to be_nil
  end

  it 'audits the budget, the alert and the key changes, never the key itself' do
    setting = create(:crm_ai_setting, account: account)
    expect(setting.audits).to be_empty

    setting.update!(self_learning_enabled: true)
    expect(setting.audits).to be_empty

    setting.update!(model: 'gpt-6-sol')
    expect(setting.audits.sole.audited_changes).to eq('model' => [nil, 'gpt-6-sol'])

    setting.update!(monthly_budget_cents: 5_000)
    expect(setting.audits.last).to have_attributes(action: 'update', associated: account,
                                                   audited_changes: { 'monthly_budget_cents' => [nil, 5_000] })

    setting.update!(api_key: 'fixture-provider-key-WXYZ')
    changes = setting.audits.last.audited_changes
    expect(changes).to include('api_key_hint' => [nil, 'WXYZ'])
    expect(changes.to_json).not_to include('fixture-provider-key')
  end

  it 'audits the OpenRouter key change by its end only' do
    setting = create(:crm_ai_setting, account: account)
    setting.update!(openrouter_api_key: 'fixture-openrouter-key-QRST')
    changes = setting.audits.last.audited_changes
    expect(changes).to include('openrouter_api_key_hint' => [nil, 'QRST'])
    expect(changes.to_json).not_to include('fixture-openrouter-key')

    create(:crm_ai_setting, monthly_budget_cents: 1_000)
    expect(Audited::Audit.where(auditable_type: described_class.name, action: 'create').count).to eq(1)
  end

  it 'encrypts the key and keeps only its last characters in clear' do
    setting = create(:crm_ai_setting, account: account, api_key: '  fixture-provider-key-WXYZ ')

    expect(setting.reload).to have_attributes(api_key: 'fixture-provider-key-WXYZ', api_key_hint: 'WXYZ', api_key_present?: true)
    expect(setting.read_attribute_before_type_cast(:api_key)).not_to include('fixture-provider-key')

    setting.update!(api_key: nil)
    expect(setting.reload).to have_attributes(api_key: nil, api_key_hint: nil, api_key_updated_at: nil)
  end

  it 'encrypts the OpenRouter key and keeps only its last characters in clear' do
    setting = create(:crm_ai_setting, account: account, openrouter_api_key: 'fixture-openrouter-key-QRST')

    expect(setting.reload).to have_attributes(openrouter_api_key_hint: 'QRST', openrouter_api_key_present?: true)
    expect(setting.read_attribute_before_type_cast(:openrouter_api_key)).not_to include('fixture-openrouter-key')
    expect(build(:crm_ai_setting, openrouter_api_key: 'short')).not_to be_valid
  end

  it 'rejects keys that are too short or have spaces' do
    expect(build(:crm_ai_setting, api_key: 'short')).not_to be_valid
    expect(build(:crm_ai_setting, api_key: 'fixture key with spaces')).not_to be_valid
    expect(build(:crm_ai_setting, api_key: 'fixture-provider-key')).to be_valid
  end
end
