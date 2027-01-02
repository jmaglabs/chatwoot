require 'rails_helper'

RSpec.describe Inboxes::FetchImapEmailsJob do
  include ActiveJob::TestHelper
  include ActionMailbox::TestHelper

  let(:account) { create(:account) }
  let(:imap_email_channel) { create(:channel_email, :imap_email, account: account) }
  let(:channel_with_imap_disabled) { create(:channel_email, :imap_email, imap_enabled: false, account: account) }
  let(:microsoft_imap_email_channel) { create(:channel_email, :microsoft_email) }

  describe '#perform' do
    it 'enqueues the job' do
      expect do
        described_class.perform_later(imap_email_channel, 1)
      end.to have_enqueued_job(described_class).on_queue('scheduled_jobs')
    end

    context 'when IMAP is disabled' do
      it 'does not fetch emails' do
        expect(Imap::FetchEmailService).not_to receive(:new)
        expect(Imap::MicrosoftFetchEmailService).not_to receive(:new)
        described_class.perform_now(channel_with_imap_disabled)
      end
    end

    context 'when IMAP reauthorization is required' do
      it 'does not fetch emails' do
        10.times do
          imap_email_channel.authorization_error!
        end

        expect(Imap::FetchEmailService).not_to receive(:new)
        # Confirm the imap_enabled flag is true to avoid false positives.
        expect(imap_email_channel.imap_enabled?).to be true

        described_class.perform_now(imap_email_channel)
      end
    end

    context 'when the inbox is being deleted' do
      let(:fetch_service) { double }

      before do
        allow(Imap::FetchEmailService).to receive(:new).with(channel: imap_email_channel, interval: 1).and_return(fetch_service)
        allow(Webmail::SyncStatus).to receive(:record_success)
        allow(Webmail::SyncStatus).to receive(:record_failure)
      end

      it 'does not connect to the mail server nor write a sync status' do
        imap_email_channel.inbox.request_deletion!
        allow(fetch_service).to receive(:perform)

        described_class.perform_now(imap_email_channel)

        expect(fetch_service).not_to have_received(:perform)
        expect(Webmail::SyncStatus).not_to have_received(:record_success)
        expect(Webmail::SyncStatus).not_to have_received(:record_failure)
      end

      it 'stops saving emails when the inbox is deleted during the fetch' do
        mailbox = double
        first_mail = instance_double(Mail::Message, message_id: 'first-message-id')
        second_mail = instance_double(Mail::Message, message_id: 'second-message-id')
        allow(Imap::ImapMailbox).to receive(:new).and_return(mailbox)
        allow(fetch_service).to receive(:perform).and_return([first_mail, second_mail])
        allow(mailbox).to receive(:process) { Inbox.find(imap_email_channel.inbox.id).request_deletion! }

        described_class.perform_now(imap_email_channel)

        expect(mailbox).to have_received(:process).once
        expect(Webmail::SyncStatus).not_to have_received(:record_success)
      end

      it 'records no failure when the fetch errors after the deletion' do
        allow(fetch_service).to receive(:perform) do
          Inbox.find(imap_email_channel.inbox.id).request_deletion!
          raise Errno::ECONNREFUSED
        end

        described_class.perform_now(imap_email_channel)

        expect(Webmail::SyncStatus).not_to have_received(:record_failure)
      end
    end

    context 'when the channel is regular imap' do
      it 'calls the imap fetch service' do
        fetch_service = double
        allow(Imap::FetchEmailService).to receive(:new).with(channel: imap_email_channel, interval: 1).and_return(fetch_service)
        allow(fetch_service).to receive(:perform).and_return([])

        described_class.perform_now(imap_email_channel)
        expect(fetch_service).to have_received(:perform)
      end

      it 'calls the imap fetch service with the correct interval' do
        fetch_service = double
        allow(Imap::FetchEmailService).to receive(:new).with(channel: imap_email_channel, interval: 4).and_return(fetch_service)
        allow(fetch_service).to receive(:perform).and_return([])

        described_class.perform_now(imap_email_channel, 4)
        expect(fetch_service).to have_received(:perform)
      end
    end

    context 'when the channel is Microsoft' do
      it 'calls the Microsoft fetch service' do
        fetch_service = double
        allow(Imap::MicrosoftFetchEmailService).to receive(:new).with(channel: microsoft_imap_email_channel, interval: 1).and_return(fetch_service)
        allow(fetch_service).to receive(:perform).and_return([])

        described_class.perform_now(microsoft_imap_email_channel)
        expect(fetch_service).to have_received(:perform)
      end
    end

    context 'when IMAP OAuth errors out' do
      it 'marks the connection as requiring authorization' do
        error_response = double
        oauth_error = OAuth2::Error.new(error_response)

        allow(Imap::MicrosoftFetchEmailService).to receive(:new)
          .with(channel: microsoft_imap_email_channel, interval: 1)
          .and_raise(oauth_error)

        allow(Redis::Alfred).to receive(:incr)

        expect(Redis::Alfred).to receive(:incr)
          .with("AUTHORIZATION_ERROR_COUNT:channel_email:#{microsoft_imap_email_channel.id}")

        described_class.perform_now(microsoft_imap_email_channel)
      end
    end

    context 'when it records the mailbox sync status' do
      let(:fetch_service) { double }

      before do
        allow(Imap::FetchEmailService).to receive(:new).with(channel: imap_email_channel, interval: 1).and_return(fetch_service)
        allow(Webmail::SyncStatus).to receive(:record_success)
        allow(Webmail::SyncStatus).to receive(:record_failure)
      end

      it 'records a successful fetch' do
        allow(fetch_service).to receive(:perform).and_return([])

        described_class.perform_now(imap_email_channel)

        expect(Webmail::SyncStatus).to have_received(:record_success).with(imap_email_channel.inbox)
        expect(Webmail::SyncStatus).not_to have_received(:record_failure)
      end

      it 'records a refused password as an auth failure' do
        response = Net::IMAP::TaggedResponse.new('A1', 'NO', Net::IMAP::ResponseText.new(nil, '[AUTHENTICATIONFAILED] Invalid credentials'), '')
        allow(fetch_service).to receive(:perform).and_raise(Net::IMAP::NoResponseError.new(response))

        described_class.perform_now(imap_email_channel)

        expect(Webmail::SyncStatus).to have_received(:record_failure).with(imap_email_channel.inbox, 'auth')
        expect(Webmail::SyncStatus).not_to have_received(:record_success)
      end

      it 'records a server that cannot be reached' do
        allow(fetch_service).to receive(:perform).and_raise(Errno::ECONNREFUSED)

        described_class.perform_now(imap_email_channel)

        expect(Webmail::SyncStatus).to have_received(:record_failure).with(imap_email_channel.inbox, 'connection')
      end

      it 'records a channel waiting for a new sign-in' do
        10.times { imap_email_channel.authorization_error! }

        described_class.perform_now(imap_email_channel)

        expect(Webmail::SyncStatus).to have_received(:record_failure).with(imap_email_channel.inbox, 'reauthorization')
      end

      it 'records nothing for a channel without IMAP' do
        described_class.perform_now(channel_with_imap_disabled)

        expect(Webmail::SyncStatus).not_to have_received(:record_failure)
        expect(Webmail::SyncStatus).not_to have_received(:record_success)
      end
    end

    context 'when the mail server keeps refusing the account' do
      let(:fetch_service) { double }
      let(:inbox) { imap_email_channel.inbox }
      let(:refusal) do
        Net::IMAP::BadResponseError.new(Net::IMAP::TaggedResponse.new('A1', 'BAD', Net::IMAP::ResponseText.new(nil, 'Not connected.'), ''))
      end

      before do
        allow(Imap::FetchEmailService).to receive(:new).with(channel: imap_email_channel, interval: 1).and_return(fetch_service)
        allow(fetch_service).to receive(:perform).and_raise(refusal)
      end

      after { Webmail::SyncStatus.clear(inbox) }

      def fetch_at(*times)
        times.each { |time| travel_to(Time.zone.parse("2026-12-16 #{time}")) { described_class.perform_now(imap_email_channel) } }
      end

      it 'leaves the provider alone until the next attempt, for longer each time' do
        fetch_at('13:00:05', '13:01:05')
        expect(fetch_service).to have_received(:perform).once

        fetch_at('13:02:05', '13:03:05', '13:04:05', '13:05:05')
        expect(fetch_service).to have_received(:perform).twice

        fetch_at('13:06:05')
        expect(fetch_service).to have_received(:perform).exactly(3).times
      end

      it 'goes back to every minute after the first fetch that works' do
        fetch_at('13:00:05')
        allow(fetch_service).to receive(:perform).and_return([])

        fetch_at('13:01:05', '13:02:05', '13:03:05', '13:04:05')

        expect(fetch_service).to have_received(:perform).exactly(4).times
        expect(Webmail::SyncStatus.for(inbox)).to include(error: nil, next_attempt_at: nil)
      end

      it 'does not take the refusals for a lost authorization' do
        fetch_at(*(0..59).map { |minute| format('13:%02d:05', minute) })

        expect(imap_email_channel.authorization_error_count).to eq(0)
        expect(imap_email_channel.reauthorization_required?).to be(false)
        expect(Webmail::SyncStatus.for(inbox)).to include(error: 'server', failing_since: Time.zone.parse('2026-12-16 13:00:05').to_i)
      end

      it 'takes a server that stopped answering for a known failure' do
        allow(fetch_service).to receive(:perform).and_raise(Timeout::Error)
        allow(ChatwootExceptionTracker).to receive(:new)

        fetch_at('13:00:05')

        expect(ChatwootExceptionTracker).not_to have_received(:new)
        expect(Webmail::SyncStatus.for(inbox)).to include(error: 'timeout')
      end

      it 'does not take a fetch of the inbox that is still running for a failure' do
        lock_key = format(Redis::Alfred::EMAIL_MESSAGE_MUTEX, inbox_id: inbox.id)
        Redis::LockManager.new.lock(lock_key)

        fetch_at('13:00:05')

        expect(fetch_service).not_to have_received(:perform)
        expect(Webmail::SyncStatus.for(inbox)).to include(last_error_at: nil, error: nil)
      ensure
        Redis::LockManager.new.unlock(lock_key)
      end
    end

    context 'when the provider does not renew the token' do
      let(:fetch_service) { double }
      let(:inbox) { microsoft_imap_email_channel.inbox }

      before do
        allow(Imap::MicrosoftFetchEmailService).to receive(:new).and_return(fetch_service)
        allow(fetch_service).to receive(:perform).and_raise(OAuth2::Error.new('invalid_grant'))
      end

      after { Webmail::SyncStatus.clear(inbox) }

      it 'asks for a new sign in after ten refusals in a row, without waiting between them' do
        10.times { described_class.perform_now(microsoft_imap_email_channel) }

        expect(fetch_service).to have_received(:perform).exactly(10).times
        expect(microsoft_imap_email_channel.reauthorization_required?).to be(true)
      end

      it 'forgets the refusals after a fetch that works' do
        9.times { described_class.perform_now(microsoft_imap_email_channel) }
        allow(fetch_service).to receive(:perform).and_return([])
        described_class.perform_now(microsoft_imap_email_channel)
        expect(microsoft_imap_email_channel.authorization_error_count).to eq(0)

        allow(fetch_service).to receive(:perform).and_raise(OAuth2::Error.new('invalid_grant'))
        described_class.perform_now(microsoft_imap_email_channel)

        expect(microsoft_imap_email_channel.authorization_error_count).to eq(1)
        expect(microsoft_imap_email_channel.reauthorization_required?).to be(false)
      end
    end

    context 'when the fetch service returns the email objects' do
      let(:inbound_mail) { instance_double(Mail::Message, message_id: 'message-id') }
      let(:failure_cache_key) { "email_failures:#{inbound_mail.message_id}" }
      let(:second_inbound_mail) { instance_double(Mail::Message, message_id: 'second-message-id') }
      let(:second_failure_cache_key) { "email_failures:#{second_inbound_mail.message_id}" }
      let(:mailbox) { double }
      let(:exception_tracker) { double }
      let(:fetch_service) { double }

      before do
        allow(Imap::ImapMailbox).to receive(:new).and_return(mailbox)
        allow(ChatwootExceptionTracker).to receive(:new).and_return(exception_tracker)

        allow(Imap::FetchEmailService).to receive(:new).with(channel: imap_email_channel, interval: 1).and_return(fetch_service)
        allow(fetch_service).to receive(:perform).and_return([inbound_mail])
      end

      after do
        Rails.cache.delete(failure_cache_key)
        Rails.cache.delete(second_failure_cache_key)
      end

      it 'calls the mailbox to create emails' do
        allow(mailbox).to receive(:process)

        expect(Imap::FetchEmailService).to receive(:new).with(channel: imap_email_channel, interval: 1).and_return(fetch_service)
        expect(fetch_service).to receive(:perform).and_return([inbound_mail])
        expect(mailbox).to receive(:process).with(inbound_mail, imap_email_channel)

        described_class.perform_now(imap_email_channel)
      end

      it 'marks the email as failed when processing times out' do
        allow(Timeout).to receive(:timeout).and_raise(Timeout::Error)
        allow(Rails.cache).to receive(:read).and_call_original
        allow(Rails.cache).to receive(:read).with(failure_cache_key).and_return(nil)

        expect(Rails.cache).to receive(:write).with(failure_cache_key, 1, expires_in: 6.hours)

        described_class.perform_now(imap_email_channel)
      end

      it 'continues processing remaining emails when one email fails' do
        allow(fetch_service).to receive(:perform).and_return([inbound_mail, second_inbound_mail])
        allow(mailbox).to receive(:process).with(inbound_mail, imap_email_channel).and_raise(StandardError)
        allow(mailbox).to receive(:process).with(second_inbound_mail, imap_email_channel)
        allow(exception_tracker).to receive(:capture_exception)

        described_class.perform_now(imap_email_channel)

        expect(mailbox).to have_received(:process).with(second_inbound_mail, imap_email_channel)
      end

      it 'skips emails that have failed multiple times recently' do
        allow(Rails.cache).to receive(:read).and_call_original
        allow(Rails.cache).to receive(:read).with(failure_cache_key).and_return(3)

        expect(mailbox).not_to receive(:process)

        described_class.perform_now(imap_email_channel)
      end

      it 'logs errors if mailbox returns errors' do
        allow(mailbox).to receive(:process).and_raise(StandardError)

        expect(exception_tracker).to receive(:capture_exception)

        described_class.perform_now(imap_email_channel)
      end
    end
  end
end
