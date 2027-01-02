require 'rails_helper'

RSpec.describe Webmail::SyncStatus do
  let!(:inbox) { create(:channel_email, :imap_email).inbox }
  let(:empty) { { last_success_at: nil, last_error_at: nil, error: nil, failing_since: nil, next_attempt_at: nil } }

  after { Redis::Alfred.delete(format(described_class::KEY, inbox_id: inbox.id)) }

  def seconds(time)
    Time.zone.parse("2026-12-16 #{time}").to_i
  end

  def at(time, &)
    travel_to(Time.zone.parse("2026-12-16 #{time}"), &)
  end

  it 'is empty before the first sync' do
    expect(described_class.for(inbox)).to eq(empty)
  end

  it 'does not show a failure or two after a sync that worked' do
    at('13:00:00') { described_class.record_success(inbox) }
    at('13:05:00') { described_class.record_failure(inbox, 'auth') }
    at('13:07:00') { described_class.record_failure(inbox, 'server') }

    expect(described_class.for(inbox)).to eq(empty.merge(last_success_at: seconds('13:00:00')))
  end

  it 'shows failures that keep coming, since when and the next attempt' do
    at('13:00:00') { described_class.record_success(inbox) }
    at('13:05:10') { described_class.record_failure(inbox, 'auth') }
    at('13:07:10') { described_class.record_failure(inbox, 'auth') }
    at('13:11:10') { described_class.record_failure(inbox, 'server') }

    expect(described_class.for(inbox)).to eq(
      last_success_at: seconds('13:00:00'), last_error_at: seconds('13:11:10'), error: 'server',
      failing_since: seconds('13:05:10'), next_attempt_at: seconds('13:19:00')
    )
  end

  it 'clears the error and the wait on the next success' do
    3.times { at('13:05:00') { described_class.record_failure(inbox, 'auth') } }
    at('13:06:00') { described_class.record_success(inbox) }

    expect(described_class.for(inbox)).to eq(empty.merge(last_success_at: seconds('13:06:00')))
    at('13:06:01') { expect(described_class.backing_off?(inbox)).to be(false) }
  end

  it 'starts a new count of failures after a success' do
    3.times { at('13:05:00') { described_class.record_failure(inbox, 'auth') } }
    at('13:06:00') { described_class.record_success(inbox) }
    at('13:07:30') { described_class.record_failure(inbox, 'auth') }

    expect(described_class.for(inbox)[:error]).to be_nil
    at('13:08:59') { expect(described_class.backing_off?(inbox)).to be(true) }
    at('13:09:00') { expect(described_class.backing_off?(inbox)).to be(false) }
  end

  it 'shows the first failure of an inbox that never synced' do
    at('13:05:10') { described_class.record_failure(inbox, 'connection') }

    expect(described_class.for(inbox)).to eq(
      last_success_at: nil, last_error_at: seconds('13:05:10'), error: 'connection',
      failing_since: seconds('13:05:10'), next_attempt_at: seconds('13:07:00')
    )
  end

  it 'shows a channel that waits for a new sign in at once, and does not wait to look again' do
    at('13:00:00') { described_class.record_success(inbox) }
    at('13:05:00') { described_class.record_failure(inbox, 'reauthorization') }

    expect(described_class.for(inbox)).to eq(
      last_success_at: seconds('13:00:00'), last_error_at: seconds('13:05:00'), error: 'reauthorization',
      failing_since: seconds('13:05:00'), next_attempt_at: nil
    )
    at('13:05:01') { expect(described_class.backing_off?(inbox)).to be(false) }
  end

  it 'forgets the status of a deleted inbox' do
    described_class.record_success(inbox)

    described_class.clear(inbox)

    expect(described_class.for(inbox)).to eq(empty)
  end

  it 'stores only known reason codes' do
    described_class.record_failure(inbox, 'secret server text')
    expect(described_class.for(inbox)[:error]).to eq('unknown')
  end

  it 'never breaks the caller when Redis fails' do
    allow(Redis::Alfred).to receive(:set).and_raise(Redis::CannotConnectError)
    allow(Redis::Alfred).to receive(:get).and_raise(Redis::CannotConnectError)

    expect { described_class.record_success(inbox) }.not_to raise_error
    expect { described_class.record_failure(inbox, 'server') }.not_to raise_error
    expect { described_class.retry_now(inbox) }.not_to raise_error
    expect(described_class.backing_off?(inbox)).to be(false)
    expect(described_class.for(inbox)).to eq(empty)
  end

  describe 'the wait between attempts' do
    def next_attempt
      described_class.for(inbox)[:next_attempt_at]
    end

    it 'grows with each failure in a row, up to half an hour, and ends on a whole minute' do
      attempts = Array.new(7) do
        at('13:00:30') { described_class.record_failure(inbox, 'server') }
        next_attempt
      end

      expect(attempts).to eq(%w[13:02:00 13:04:00 13:08:00 13:15:00 13:30:00 13:30:00 13:30:00].map { |time| seconds(time) })
    end

    it 'holds the fetch until the next attempt' do
      at('13:00:30') { described_class.record_failure(inbox, 'server') }

      at('13:01:59') { expect(described_class.backing_off?(inbox)).to be(true) }
      at('13:02:00') { expect(described_class.backing_off?(inbox)).to be(false) }
    end

    it 'never goes past the last minutes of the day, which have no wait' do
      5.times { at('23:40:00') { described_class.record_failure(inbox, 'server') } }
      expect(next_attempt).to eq(seconds('23:55:00'))

      at('23:55:10') { described_class.record_failure(inbox, 'server') }
      expect(next_attempt).to be_nil
      at('23:55:11') { expect(described_class.backing_off?(inbox)).to be(false) }
    end

    it 'takes the end of the day from the time zone of the installation' do
      Time.use_zone('Asia/Tokyo') do
        5.times { at('23:40:00') { described_class.record_failure(inbox, 'server') } }

        expect(next_attempt).to eq(seconds('23:55:00'))
      end
    end

    it 'does not wait after a failure that never reached the mail server' do
      at('13:00:30') { described_class.record_failure(inbox, 'auth', wait: false) }

      at('13:00:31') { expect(described_class.backing_off?(inbox)).to be(false) }
      expect(described_class.for(inbox)).to include(error: 'auth', next_attempt_at: nil)
    end

    it 'tries again right away when asked, and still shows the problem' do
      at('13:00:30') { described_class.record_failure(inbox, 'server') }

      described_class.retry_now(inbox)

      at('13:00:31') { expect(described_class.backing_off?(inbox)).to be(false) }
      expect(described_class.for(inbox)).to include(error: 'server', next_attempt_at: nil)
    end

    it 'writes nothing for an inbox that is not waiting' do
      described_class.retry_now(inbox)

      expect(Redis::Alfred.get(format(described_class::KEY, inbox_id: inbox.id))).to be_nil
    end
  end

  describe 'the inbox list kept by the browsers' do
    before { allow(inbox).to receive(:update_account_cache) }

    it 'is refreshed when the problem shown changes, not on every attempt' do
      described_class.record_success(inbox)
      2.times { described_class.record_failure(inbox, 'server') }
      expect(inbox).not_to have_received(:update_account_cache)

      2.times { described_class.record_failure(inbox, 'server') }
      expect(inbox).to have_received(:update_account_cache).once

      described_class.record_success(inbox)
      described_class.record_success(inbox)
      expect(inbox).to have_received(:update_account_cache).twice
    end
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
      expect(described_class.reason_for(Timeout::Error.new)).to eq('timeout')
      expect(described_class.reason_for(Errno::ECONNREFUSED.new)).to eq('connection')
      expect(described_class.reason_for(SocketError.new)).to eq('connection')
      expect(described_class.reason_for(StandardError.new('boom'))).to eq('unknown')
    end
  end
end
