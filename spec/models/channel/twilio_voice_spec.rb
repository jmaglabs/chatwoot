require 'rails_helper'

RSpec.describe Channel::TwilioVoice do
  include_context 'with Twilio voice encryption'

  let(:account) { create(:account) }

  describe 'credentials' do
    it 'stores the auth token and the API key secret encrypted' do
      channel = create(:channel_twilio_voice, account: account, auth_token: 'plain-auth-token', api_key_secret: 'plain-key-secret')

      raw = described_class.connection.select_one("SELECT auth_token, api_key_secret FROM channel_twilio_voice WHERE id = #{channel.id}")
      expect(raw['auth_token']).not_to include('plain-auth-token')
      expect(raw['api_key_secret']).not_to include('plain-key-secret')
      expect(channel.reload.auth_token).to eq('plain-auth-token')
      expect(channel.api_key_secret).to eq('plain-key-secret')
    end

    it 'refuses to store secrets when encryption is not configured' do
      allow(described_class).to receive(:encryption_ready?).and_return(false)
      channel = build(:channel_twilio_voice, account: account)

      expect(channel).not_to be_valid
      expect(channel.errors[:base]).to include('encryption_unavailable')
    end

    it 'keeps the stored secrets when the settings form sends them blank' do
      channel = create(:channel_twilio_voice, account: account, auth_token: 'kept-token', api_key_secret: 'kept-secret')

      channel.update!(auth_token: '', api_key_secret: nil, ring_seconds: 30)

      expect(channel.reload).to have_attributes(auth_token: 'kept-token', api_key_secret: 'kept-secret', ring_seconds: 30)
    end
  end

  describe 'validations' do
    it 'normalizes the number and requires E.164' do
      expect(build(:channel_twilio_voice, account: account, phone_number: '+55 (11) 3333-4444')).to be_valid
      expect(build(:channel_twilio_voice, account: account, phone_number: '1133334444')).not_to be_valid
    end

    it 'checks the Twilio SID formats' do
      channel = build(:channel_twilio_voice, account: account, account_sid: 'SK123', twiml_app_sid: 'nope')

      expect(channel).not_to be_valid
      expect(channel.errors.attribute_names).to include(:account_sid, :twiml_app_sid)
    end

    it 'allows one inbox per number and many voice inboxes per account' do
      create(:channel_twilio_voice, account: account, phone_number: '+551133334444')
      create(:channel_twilio_voice, account: account, phone_number: '+551133335555')

      expect(account.twilio_voice_channels.count).to eq(2)
      expect(build(:channel_twilio_voice, account: create(:account), phone_number: '+551133334444')).not_to be_valid
    end

    it 'limits the ring time' do
      expect(build(:channel_twilio_voice, account: account, ring_seconds: 5)).not_to be_valid
    end
  end

  describe 'identity' do
    let(:user) { create(:user, account: account) }

    it 'round-trips the agent identity only for the same account' do
      identity = described_class.identity_for(user, account.id)

      expect(described_class.user_id_from_identity("client:#{identity}", account.id)).to eq(user.id)
      expect(described_class.user_id_from_identity("client:#{identity}", account.id + 1)).to be_nil
      expect(described_class.user_id_from_identity('+5511999999999', account.id)).to be_nil
    end

    it 'signs an outgoing-only access token for the TwiML App' do
      channel = create(:channel_twilio_voice, account: account)

      payload, = JWT.decode(channel.access_token_for(user), channel.api_key_secret, true, algorithm: 'HS256')

      expect(payload['iss']).to eq(channel.api_key_sid)
      expect(payload['sub']).to eq(channel.account_sid)
      expect(payload.dig('grants', 'identity')).to eq("cw_#{account.id}_#{user.id}")
      expect(payload.dig('grants', 'voice', 'outgoing', 'application_sid')).to eq(channel.twiml_app_sid)
      expect(payload.dig('grants', 'voice')).not_to have_key('incoming')
    end
  end

  it 'is unavailable without the public URL Twilio calls back' do
    expect(described_class.available?).to be(true)
    with_modified_env(FRONTEND_URL: '') { expect(described_class.available?).to be(false) }
  end

  it 'gives the URLs to paste in the Twilio Console' do
    channel = create(:channel_twilio_voice, account: account)

    expect(channel.webhook_urls).to eq(
      twiml_app_voice_url: 'http://localhost:3000/twilio/voice/outbound',
      number_voice_url: "http://localhost:3000/twilio/voice/#{channel.webhook_token}/incoming",
      number_status_callback_url: "http://localhost:3000/twilio/voice/#{channel.webhook_token}/status"
    )
  end
end
