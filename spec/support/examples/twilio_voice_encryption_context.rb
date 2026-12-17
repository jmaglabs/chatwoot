# Active Record encryption for "Ligação (Twilio)" specs: a test key and a public URL for this example only
# (CI runs without the ACTIVE_RECORD_ENCRYPTION_* keys and without FRONTEND_URL).
RSpec.shared_context 'with Twilio voice encryption' do
  around do |example|
    test_key = ActiveRecord::Encryption::Key.new('twilio-voice-credential-test-k32')
    key_provider = ActiveRecord::Encryption::KeyProvider.new([test_key])
    with_modified_env(FRONTEND_URL: 'http://localhost:3000') do
      ActiveRecord::Encryption.with_encryption_context(key_provider: key_provider) { example.run }
    end
  end

  # Stub the channel, not Chatwoot.encryption_configured?: other models read that when their class loads
  # (`encrypts ... if Chatwoot.encryption_configured?`) and would keep encryption on in later specs.
  before { allow(Channel::TwilioVoice).to receive(:encryption_ready?).and_return(true) }
end
