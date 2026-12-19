require 'rails_helper'

RSpec.describe Webmail::SyncStatus do
  let!(:inbox) { create(:channel_email, :imap_email).inbox }

  after { Redis::Alfred.delete(format(described_class::KEY, inbox_id: inbox.id)) }

  it 'is empty before the first sync' do
    expect(described_class.for(inbox)).to eq(last_success_at: nil, last_error_at: nil, error: nil)
  end

  it 'keeps the last success when a later sync fails and clears the error on the next success' do
    travel_to(Time.zone.parse('2026-12-16 13:00:00 UTC')) { described_class.record_success(inbox) }
    travel_to(Time.zone.parse('2026-12-16 13:05:00 UTC')) { described_class.record_failure(inbox, 'auth') }

    expect(described_class.for(inbox)).to eq(
      last_success_at: Time.zone.parse('2026-12-16 13:00:00 UTC').to_i,
      last_error_at: Time.zone.parse('2026-12-16 13:05:00 UTC').to_i,
      error: 'auth'
    )

    travel_to(Time.zone.parse('2026-12-16 13:06:00 UTC')) { described_class.record_success(inbox) }
    expect(described_class.for(inbox)).to eq(
      last_success_at: Time.zone.parse('2026-12-16 13:06:00 UTC').to_i, last_error_at: nil, error: nil
    )
  end

  it 'forgets the status of a deleted inbox' do
    described_class.record_success(inbox)

    described_class.clear(inbox)

    expect(described_class.for(inbox)).to eq(last_success_at: nil, last_error_at: nil, error: nil)
  end

  it 'stores only known reason codes' do
    described_class.record_failure(inbox, 'secret server text')
    expect(described_class.for(inbox)[:error]).to eq('unknown')
  end

  it 'never breaks the caller when Redis fails' do
    allow(Redis::Alfred).to receive(:set).and_raise(Redis::CannotConnectError)
    allow(Redis::Alfred).to receive(:get).and_raise(Redis::CannotConnectError)

    expect { described_class.record_success(inbox) }.not_to raise_error
    expect(described_class.for(inbox)).to eq(last_success_at: nil, last_error_at: nil, error: nil)
  end

  describe '.reason_for' do
    def no_response(text)
      Net::IMAP::NoResponseError.new(Net::IMAP::TaggedResponse.new('A1', 'NO', Net::IMAP::ResponseText.new(nil, text), ''))
    end

    it 'tells a refused password from other server answers' do
      expect(described_class.reason_for(no_response('[AUTHENTICATIONFAILED] Invalid credentials (Failure)'))).to eq('auth')
      expect(described_class.reason_for(no_response('LOGIN failed.'))).to eq('auth')
      expect(described_class.reason_for(no_response('Mailbox does not exist'))).to eq('server')
      expect(described_class.reason_for(OAuth2::Error.new('invalid_grant'))).to eq('auth')
    end

    it 'maps network, certificate and unexpected errors' do
      expect(described_class.reason_for(OpenSSL::SSL::SSLError.new)).to eq('ssl')
      expect(described_class.reason_for(Net::OpenTimeout.new)).to eq('timeout')
      expect(described_class.reason_for(Errno::ECONNREFUSED.new)).to eq('connection')
      expect(described_class.reason_for(SocketError.new)).to eq('connection')
      expect(described_class.reason_for(StandardError.new('boom'))).to eq('unknown')
    end
  end
end
