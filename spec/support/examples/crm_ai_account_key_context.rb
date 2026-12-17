# The account AI key is encrypted (Active Record Encryption). Specs that save one
# run with a test key and with encryption reported as configured (for this model only:
# other models read Chatwoot.encryption_configured? once, when they are loaded).
RSpec.shared_context 'with CRM AI account key encryption' do
  around do |example|
    test_key = ActiveRecord::Encryption::Key.new('crm-ai-account-key-test-key-32by')
    key_provider = ActiveRecord::Encryption::KeyProvider.new([test_key])
    ActiveRecord::Encryption.with_encryption_context(key_provider: key_provider) { example.run }
  end

  before { allow(CrmAiSetting).to receive(:encryption_available?).and_return(true) }
end
