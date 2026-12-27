require 'rails_helper'

RSpec.describe CrmAiProviderKey do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }

  it 'keeps the keys of each provider of the account, encrypted, with their last characters and date' do
    key = create(:crm_ai_provider_key, account: account, provider: ' Anthropic ', api_key: '  fixture-provider-key-WXYZ ')
    create(:crm_ai_provider_key, account: account, provider: 'openai')
    create(:crm_ai_provider_key, provider: 'anthropic')

    expect(key.reload).to have_attributes(provider: 'anthropic', api_key: 'fixture-provider-key-WXYZ', api_key_hint: 'WXYZ')
    expect(key.api_key_updated_at).to be_present
    expect(key.read_attribute_before_type_cast(:api_key)).not_to include('fixture-provider-key')
    create(:crm_ai_provider_key, account: account, provider: 'anthropic', name: '  Conta   nova ')
    expect(described_class.where(account: account, provider: 'anthropic').order(:id).last.name).to eq('Conta nova')
    expect(described_class.for(account, 'anthropic')).to eq(key)
    expect(described_class.for(account, 'gemini')).to be_nil
  end

  it 'refuses an unknown provider and a key that is blank, short or has spaces' do
    expect(build(:crm_ai_provider_key, provider: 'openrouter')).not_to be_valid
    ['', 'short', 'fixture key with spaces'].each { |value| expect(build(:crm_ai_provider_key, api_key: value)).not_to be_valid }
  end

  it 'takes up to ten keys of a provider, with names of up to 60 characters' do
    stub_const('CrmAiAccountKey::MAX_PER_PROVIDER', 1)
    create(:crm_ai_provider_key, account: account)

    expect(build(:crm_ai_provider_key, account: account)).not_to be_valid
    expect(build(:crm_ai_provider_key, account: account, provider: 'gemini')).to be_valid
    expect(build(:crm_ai_provider_key, name: 'a' * 61)).not_to be_valid
  end

  it 'forgets that the provider refused it when the key is another one' do
    key = create(:crm_ai_provider_key, account: account)
    key.refused!('unauthorized')
    expect(key.reload).to have_attributes(resting?: true, last_error_code: 'unauthorized')

    key.update!(name: 'Loja')
    expect(key).to be_resting
    key.update!(api_key: 'fixture-provider-key-QRST')
    expect(key.reload).to have_attributes(resting?: false, last_error_code: nil)
  end

  it 'refuses a key when the server cannot encrypt it' do
    allow(CrmAiSetting).to receive(:encryption_available?).and_return(false)

    key = build(:crm_ai_provider_key)

    expect(key).not_to be_valid
    expect(key.errors[:api_key]).to eq([I18n.t('crm_ai_settings.errors.encryption_unavailable')])
  end

  it 'audits who saved, changed or removed a key, never the key itself' do
    key = create(:crm_ai_provider_key, account: account, api_key: 'fixture-provider-key-WXYZ')
    key.update!(api_key: 'fixture-provider-key-QRST')
    key.destroy!

    audits = Audited::Audit.where(auditable_type: described_class.name).order(:id)
    expect(audits.pluck(:action)).to eq(%w[create update destroy])
    expect(audits.map(&:associated)).to all(eq(account))
    expect(audits.second.audited_changes['api_key_hint']).to eq(%w[WXYZ QRST])
    expect(audits.to_json).not_to include('fixture-provider-key')
    expect(audits.flat_map { |audit| audit.audited_changes.keys }).not_to include('api_key')
  end

  it 'is removed with its account' do
    create(:crm_ai_provider_key, account: account)

    expect { account.destroy! }.to change(described_class, :count).by(-1)
  end

  # The previous image reads its only key from crm_ai_settings.
  describe 'columns of the previous image' do
    let!(:setting) { create(:crm_ai_setting, account: account) }

    it 'follow the key of the provider they hold, encrypted' do
      key = create(:crm_ai_provider_key, account: account, provider: 'anthropic', api_key: 'fixture-provider-key-WXYZ')
      expect(setting.reload).to have_attributes(provider: 'anthropic', api_key: 'fixture-provider-key-WXYZ', api_key_hint: 'WXYZ')
      expect(setting.read_attribute_before_type_cast(:api_key)).not_to include('fixture-provider-key')

      create(:crm_ai_provider_key, account: account, provider: 'gemini')
      expect(setting.reload.provider).to eq('anthropic')

      key.update!(api_key: 'fixture-provider-key-QRST')
      expect(setting.reload.api_key).to eq('fixture-provider-key-QRST')
    end

    it 'follow the first of several keys, and the next one when it is removed' do
      first = create(:crm_ai_provider_key, account: account, api_key: 'fixture-provider-key-1111')
      create(:crm_ai_provider_key, account: account, api_key: 'fixture-provider-key-2222')
      expect(setting.reload.api_key_hint).to eq('1111')

      first.destroy!
      expect(setting.reload).to have_attributes(api_key: 'fixture-provider-key-2222', api_key_hint: '2222')
    end

    it 'are cleared when that key is removed, and only then' do
      key = create(:crm_ai_provider_key, account: account, provider: 'openai')
      create(:crm_ai_provider_key, account: account, provider: 'gemini').destroy!
      expect(setting.reload).to be_api_key_present

      key.destroy!
      expect(setting.reload).to have_attributes(api_key: nil, api_key_hint: nil, api_key_updated_at: nil, api_base_url: nil)
    end
  end
end
