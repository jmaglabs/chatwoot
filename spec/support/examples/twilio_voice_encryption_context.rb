# Active Record encryption for "Ligação (Twilio)" specs: a test key for this example only, and the
# voice channel reported as available (CI runs without the ACTIVE_RECORD_ENCRYPTION_* keys).
RSpec.shared_context 'with Twilio voice encryption' do
  around do |example|
    test_key = ActiveRecord::Encryption::Key.new('twilio-voice-credential-test-k32')
    key_provider = ActiveRecord::Encryption::KeyProvider.new([test_key])
    ActiveRecord::Encryption.with_encryption_context(key_provider: key_provider) { example.run }
  end

  # Stub the channel, not Chatwoot.encryption_configured?: other models read that when their class loads
  # (`encrypts ... if Chatwoot.encryption_configured?`) and would keep encryption on in later specs.
  before { allow(Channel::TwilioVoice).to receive(:available?).and_return(true) }
end
