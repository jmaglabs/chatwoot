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

# The account has a main AI, which AI without an agent uses, and the
# calls reach the given RubyLLM context instead of the provider.
RSpec.shared_context 'with the account AI' do
  include_context 'with CRM AI account key encryption'

  let(:ai_setting) do
    create(:crm_ai_setting, :with_api_key, account: account).tap do |setting|
      choose_main_ai(account, 'openai', 'gpt-5.2')
      setting.reload
    end
  end

  before { ai_setting }

  # The account key stays inside Crm::Ai::AccountProvider: stub the context it yields.
  def stub_account_context(context = nil, error: nil)
    allow(Crm::Ai::AccountProvider).to receive(:new).and_wrap_original do |original, *args, **options|
      original.call(*args, **options).tap do |provider|
        error ? allow(provider).to(receive(:with_context).and_raise(error)) : allow(provider).to(receive(:with_context).and_yield(context))
      end
    end
  end
end
