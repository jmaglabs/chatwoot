require 'rails_helper'

RSpec.describe Crm::Ai::InstanceKeysCopy do
  include_context 'with CRM AI account key encryption'

  let!(:account) { create(:account, id: described_class::TARGET_ACCOUNT_ID) }

  def set_instance(name, value)
    InstallationConfig.find_or_initialize_by(name: name).update!(value: value)
  end

  before do
    set_instance('CAPTAIN_OPEN_AI_API_KEY', 'fixture-instance-openai-AAAA')
    set_instance('CAPTAIN_OPENROUTER_API_KEY', 'fixture-instance-router-BBBB')
  end

  it 'copies the OpenAI and OpenRouter keys to account 1, encrypted, without printing them' do
    result = described_class.new.perform

    setting = CrmAiSetting.find_by!(account_id: account.id)
    expect(setting).to have_attributes(provider: 'openai', api_key: 'fixture-instance-openai-AAAA', api_key_hint: 'AAAA',
                                       openrouter_api_key: 'fixture-instance-router-BBBB', openrouter_api_key_hint: 'BBBB')
    expect(setting.read_attribute_before_type_cast(:api_key)).not_to include('fixture-instance-openai')
    expect(result).to eq("copied to account #{account.id}: provider key, OpenRouter key")
    expect(result).not_to include('fixture')
  end

  it 'records the copy in the audit log, with only the end of each key' do
    described_class.new.perform

    changes = Audited::Audit.where(auditable_type: 'CrmAiSetting').sole.audited_changes
    expect(changes).to include('api_key_hint' => 'AAAA', 'openrouter_api_key_hint' => 'BBBB', 'provider' => 'openai')
    expect(changes.to_json).not_to include('fixture-instance')
  end

  it 'copies the model and a custom OpenAI address that passes the checks' do
    set_instance('CAPTAIN_OPEN_AI_MODEL', 'gpt-6-luna')
    set_instance('CAPTAIN_OPEN_AI_ENDPOINT', 'https://llm.example.com/')
    allow(Integrations::ExternalContactLookup::EndpointPolicy).to receive(:violation).and_return(nil)

    described_class.new.perform

    expect(CrmAiSetting.sole).to have_attributes(model: 'gpt-6-luna', api_base_url: 'https://llm.example.com/v1')
  end

  it 'uses the provider the instance chose for triage when it has a key' do
    set_instance('CRM_TRIAGE_PROVIDER', 'anthropic')
    set_instance('CRM_TRIAGE_ANTHROPIC_API_KEY', 'fixture-instance-anthropic-CCCC')
    set_instance('CRM_TRIAGE_ANTHROPIC_MODEL', 'claude-haiku-4-5')

    described_class.new.perform

    expect(CrmAiSetting.sole).to have_attributes(provider: 'anthropic', api_key_hint: 'CCCC', model: 'claude-haiku-4-5', api_base_url: nil)
  end

  it 'never overwrites keys the account already saved' do
    create(:crm_ai_setting, :with_api_key, :with_openrouter_key, account: account)

    expect(described_class.new.perform).to eq('nothing to copy')
    expect(CrmAiSetting.sole).to have_attributes(api_key: 'fixture-provider-key', openrouter_api_key: 'fixture-openrouter-key')
  end

  it 'copies only to account 1 when the installation has other accounts' do
    other = create(:account, id: described_class::TARGET_ACCOUNT_ID + 1000)

    expect(described_class.new.perform).to start_with("copied to account #{account.id}")
    expect(CrmAiSetting.where(account_id: other.id)).to be_empty
  end

  it 'does nothing when account 1 does not exist' do
    account.destroy!

    expect(described_class.new.perform).to start_with('skipped')
    expect(CrmAiSetting.count).to eq(0)
  end

  it 'does nothing when encryption is not configured' do
    allow(CrmAiSetting).to receive(:encryption_available?).and_return(false)

    expect(described_class.new.perform).to start_with('skipped')
    expect(CrmAiSetting.count).to eq(0)
  end

  it 'does nothing when the instance has no AI keys' do
    InstallationConfig.where(name: %w[CAPTAIN_OPEN_AI_API_KEY CAPTAIN_OPENROUTER_API_KEY]).delete_all

    expect(described_class.new.perform).to eq('nothing to copy')
    expect(CrmAiSetting.count).to eq(0)
  end
end
