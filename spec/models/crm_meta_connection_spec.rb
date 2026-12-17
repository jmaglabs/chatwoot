require 'rails_helper'

RSpec.describe CrmMetaConnection do
  include_context 'with the Meta CAPI module on'

  let(:account) { create(:account) }

  describe '.for' do
    it 'returns unsaved defaults when the account has no row' do
      connection = described_class.for(account)

      expect(connection).to be_new_record
      expect(connection).to have_attributes(enabled: false, token_status: 'missing', currency: 'BRL', test_mode: false,
                                            ldu_enabled: false)
    end
  end

  describe '#token=' do
    it 'saves a new token as unchecked and blank as missing' do
      connection = described_class.for(account)
      connection.token = '  EAAnew  '
      expect(connection).to have_attributes(access_token: 'EAAnew', token_status: 'unchecked')

      connection.token = ''
      expect(connection).to have_attributes(access_token: nil, token_status: 'missing')
    end
  end

  describe 'validations' do
    it 'needs a saved token and the current terms to turn sending on' do
      connection = described_class.for(account)
      connection.enabled = true

      expect(connection).not_to be_valid
      expect(connection.errors.attribute_names).to include(:access_token, :terms_version)
    end

    it 'refuses to turn on with a token Meta refused' do
      connection = build(:crm_meta_connection, :configured, account: account, token_status: 'invalid', enabled: true)

      expect(connection).not_to be_valid
      expect(connection.errors.attribute_names).to include(:token_status)
    end

    it 'asks the terms again when their version changes' do
      connection = build(:crm_meta_connection, :configured, account: account, terms_version: '2020-01-01')

      expect(connection.terms_accepted?).to be(false)
    end

    it 'normalizes the currency and checks its format' do
      connection = described_class.for(account)
      connection.currency = ' usd '
      expect(connection).to be_valid
      expect(connection.currency).to eq('USD')

      connection.currency = 'REAL'
      expect(connection).not_to be_valid
    end

    it 'checks the test code format' do
      connection = described_class.for(account)
      connection.test_event_code = 'TEST12345'
      expect(connection).to be_valid

      connection.test_event_code = 'bad code!'
      expect(connection).not_to be_valid
    end
  end

  describe '#ready?' do
    it 'is true only with sending on, a usable token and the terms accepted' do
      connection = create(:crm_meta_connection, :configured, account: account, enabled: true)
      expect(connection.ready?).to be(true)

      connection.update!(token_status: 'unchecked')
      expect(connection.ready?).to be(true)

      connection.update_columns(token_status: 'missing_permission') # rubocop:disable Rails/SkipsModelValidations
      expect(connection.ready?).to be(false)
    end

    it 'is false while the account module is off' do
      connection = create(:crm_meta_connection, :configured, account: account, enabled: true)
      allow(MetaCapi::Gate).to receive(:module_on?).with(account).and_return(false)

      expect(connection.ready?).to be(false)
    end
  end

  it 'never serializes or logs the token' do
    connection = create(:crm_meta_connection, :configured, account: account)

    expect(connection.as_json).not_to have_key('access_token')
    expect(connection.inspect).not_to include('EAAtesttoken123')
  end
end
