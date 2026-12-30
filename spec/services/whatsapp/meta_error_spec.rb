require 'rails_helper'

RSpec.describe Whatsapp::MetaError do
  let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:inbox_name) { channel.inbox.name }

  def error(code, subcode: nil, message: 'Meta text')
    described_class.new('code' => code, 'error_subcode' => subcode, 'message' => message)
  end

  describe '#kind' do
    {
      [190, nil] => :token, [102, 463] => :token, [102, 467] => :token,
      [10, nil] => :permission, [200, nil] => :permission,
      [100, nil] => :parameter, [131_008, nil] => :parameter,
      [4, nil] => :rate_limit, [80_007, nil] => :rate_limit,
      [1, nil] => :generic
    }.each do |(code, subcode), kind|
      it "sorts code #{code}#{" subcode #{subcode}" if subcode} as #{kind}" do
        expect(error(code, subcode: subcode).kind).to eq(kind)
      end
    end

    it 'sorts a missing error as generic' do
      expect(described_class.new(nil).kind).to eq(:generic)
    end
  end

  describe '#user_message' do
    it 'tells where to paste a new token, in Portuguese' do
      channel.update!(provider_config: channel.provider_config.merge('source' => 'manual', 'app_secret' => 'secret'))
      text = error(190).user_message(channel, locale: :pt_BR)

      expect(text).to eq("A conexão com a Meta expirou na caixa #{inbox_name}. " \
                         "Cole um token permanente em Configurações › Conexões › #{inbox_name} › Configuração.")
    end

    it 'asks to reconnect an embedded signup inbox' do
      expect(error(190).user_message(channel)).to eq(I18n.t('whatsapp_meta_errors.token_expired_embedded', inbox: inbox_name))
    end

    it 'never shows the raw Meta text' do
      [190, 10, 100, 4, 1].each do |code|
        expect(error(code, message: 'Session has expired').user_message(channel, locale: :pt_BR)).not_to include('Session has expired')
      end
    end

    it 'gives the code for other errors' do
      expect(error(1).user_message(channel)).to eq(I18n.t('whatsapp_meta_errors.generic_with_code', code: 1))
      expect(described_class.new(nil).user_message(channel)).to eq(I18n.t('whatsapp_meta_errors.generic'))
    end
  end

  describe '#log_details' do
    it 'keeps the Meta text but filters access tokens' do
      details = error(190, subcode: 463, message: 'Bad token access_token=EAAB1234567890abcdef expired').log_details

      expect(details).to eq('code=190 subcode=463 meta_message=Bad token [FILTERED] expired')
    end
  end

  describe '.track' do
    let(:failed) do
      instance_double(HTTParty::Response, success?: false, parsed_response: { 'error' => { 'code' => 190, 'message' => 'expired' } })
    end
    let(:worked) { instance_double(HTTParty::Response, success?: true, parsed_response: {}) }

    it 'marks the inbox on a refused token and clears it on a call that works' do
      expect(described_class.track(channel, failed)).to be_token_invalid
      expect(channel).to be_meta_token_rejected

      expect(described_class.track(channel, worked)).to be_nil
      expect(channel).not_to be_meta_token_rejected
    end

    it 'does not mark the inbox for other errors' do
      other = instance_double(HTTParty::Response, success?: false, parsed_response: { 'error' => { 'code' => 100 } })

      described_class.track(channel, other)

      expect(channel).not_to be_meta_token_rejected
    end
  end
end
