require 'rails_helper'

RSpec.describe CrmAiVoiceKey do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }

  it 'keeps the key encrypted with only its end in the clear' do
    key = create(:crm_ai_voice_key, account: account, api_key: 'fixture-voice-key-1234')

    expect(key.api_key_hint).to eq('1234')
    expect(key.api_key_updated_at).to be_present
    expect(described_class.connection.select_value("SELECT api_key FROM crm_ai_voice_keys WHERE id = #{key.id}")).not_to include('fixture')
  end

  it 'accepts only the services with a key of their own, once per account' do
    expect(build(:crm_ai_voice_key, account: account, provider: 'openai')).not_to be_valid
    create(:crm_ai_voice_key, account: account)
    expect(build(:crm_ai_voice_key, account: account)).not_to be_valid
  end
end
