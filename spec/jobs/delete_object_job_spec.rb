require 'rails_helper'

RSpec.describe DeleteObjectJob, type: :job do
  describe '#perform' do
    context 'when object is heavy (Inbox)' do
      let!(:account) { create(:account) }
      let!(:inbox) { create(:inbox, account: account) }

      before do
        create_list(:conversation, 3, account: account, inbox: inbox)
        ReportingEvent.create!(account: account, inbox: inbox, name: 'inbox_metric', value: 1.0)
      end

      it 'enqueues on the low queue' do
        expect { described_class.perform_later(inbox) }
          .to have_enqueued_job(described_class).with(inbox).on_queue('low')
      end

      it 'pre-deletes heavy associations and then destroys the object' do
        conv_ids = inbox.conversations.pluck(:id)
        ci_ids = inbox.contact_inboxes.pluck(:id)
        contact_ids = inbox.contacts.pluck(:id)
        re_ids = inbox.reporting_events.pluck(:id)

        described_class.perform_now(inbox)

        # Reload associations to ensure database state is current
        expect(Conversation.where(id: conv_ids).reload).to be_empty
        expect(ContactInbox.where(id: ci_ids).reload).to be_empty
        expect(ReportingEvent.where(id: re_ids).reload).to be_empty
        # Contacts should not be deleted for inbox destroy
        expect(Contact.where(id: contact_ids).reload).not_to be_empty
        expect { inbox.reload }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end

    # The database removes the calls with the inbox or the account, before the jobs that delete their files run.
    context 'when there are recorded calls' do
      include_context 'with Twilio voice encryption'

      let(:account) { create(:account) }
      let(:twilio_inbox) { create(:channel_twilio_voice, account: account).inbox }
      let(:whatsapp_inbox) do
        create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox
      end
      let!(:twilio_blob) do
        call = create(:twilio_voice_call, inbox: twilio_inbox, conversation: create(:conversation, account: account, inbox: twilio_inbox))
        call.recordings.attach(io: StringIO.new('áudio fictício'), filename: 'twilio.mp3')
        call.recordings.sole.blob
      end
      let!(:whatsapp_blobs) do
        call = WhatsappVoiceCall.create!(account: account, inbox: whatsapp_inbox, status: 'completed', provider_call_id: 'wacid.FICTICIO',
                                         conversation: create(:conversation, account: account, inbox: whatsapp_inbox))
        call.recording.attach(io: StringIO.new('áudio fictício'), filename: 'whatsapp.ogg')
        call.transcript.attach(io: StringIO.new('{}'), filename: 'whatsapp.json')
        [call.recording.blob, call.transcript.blob]
      end

      before { stub_request(:any, /graph\.facebook\.com/).to_return(status: 200, body: '{}') }

      def delete_files
        perform_enqueued_jobs(only: [TwilioVoice::PurgeRecordingsJob, Whatsapp::VoiceCalls::PurgeCapturesJob])
        perform_enqueued_jobs(only: ActiveStorage::PurgeJob)
      end

      def expect_deleted(blobs)
        expect(ActiveStorage::Attachment.where(blob_id: blobs.map(&:id))).to be_empty
        expect(ActiveStorage::Blob.where(id: blobs.map(&:id))).to be_empty
        expect(blobs.map { |blob| blob.service.exist?(blob.key) }).to all(be(false))
      end

      it 'deletes the files after each inbox is gone', :aggregate_failures do
        described_class.perform_now(twilio_inbox)
        described_class.perform_now(whatsapp_inbox)
        expect(TwilioVoiceCall.count + WhatsappVoiceCall.count).to eq(0)
        delete_files

        expect_deleted([twilio_blob, *whatsapp_blobs])
      end

      it 'deletes the files after the account is gone', :aggregate_failures do
        described_class.perform_now(account)
        expect(TwilioVoiceCall.count + WhatsappVoiceCall.count).to eq(0)
        delete_files

        expect_deleted([twilio_blob, *whatsapp_blobs])
      end
    end

    context 'when the inbox is an email inbox of the Webmail', :webmail do
      let!(:account) { create(:account) }
      let!(:inbox) { create(:channel_email, :imap_email, account: account).inbox }
      let!(:other_inbox) { create(:channel_email, account: account, email: 'other@acme.test').inbox }
      let(:user) { create(:user, account: account, role: :administrator) }
      let!(:thread) { create_webmail_thread(inbox: inbox, outgoing: true) }
      let!(:kept_thread) { create_webmail_thread(inbox: other_inbox) }

      before do
        attachment = thread.messages.first.attachments.new(account_id: account.id, file_type: :image)
        attachment.file.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
        attachment.save!
        create(:mailbox_star, conversation: thread, user: user)
        MailboxThreadState.move!(conversation: create_webmail_thread(inbox: inbox), folder: 'trash')
        create(:mailbox_draft, account: account, user: user, inbox: inbox)
        create(:mailbox_draft, account: account, user: user, conversation: thread, mode: 'reply')
        create(:mailbox_draft, account: account, user: user, inbox: other_inbox)
        Webmail::SyncStatus.record_success(inbox)
        inbox.request_deletion!
      end

      it 'leaves nothing of the inbox behind in Chatwoot', :aggregate_failures do
        conversation_ids = inbox.conversations.pluck(:id)
        message_ids = inbox.messages.pluck(:id)
        blob_ids = Attachment.where(message_id: message_ids).map { |item| item.file.blob.id }

        perform_enqueued_jobs { described_class.perform_now(inbox, user) }

        expect(Inbox.where(id: inbox.id)).to be_empty
        expect(Conversation.where(id: conversation_ids)).to be_empty
        expect(Message.where(id: message_ids)).to be_empty
        expect(Attachment.where(message_id: message_ids)).to be_empty
        expect(ActiveStorage::Blob.where(id: blob_ids)).to be_empty
        expect(MailboxDraft.where(inbox_id: inbox.id)).to be_empty
        expect(MailboxStar.where(conversation_id: conversation_ids)).to be_empty
        expect(MailboxThreadState.where(conversation_id: conversation_ids)).to be_empty
        expect(ContactInbox.where(inbox_id: inbox.id)).to be_empty
        expect(Webmail::SyncStatus.for(inbox)).to include(last_success_at: nil, last_error_at: nil, error: nil)
      end

      it 'removes everything in this job, without waiting for follow-up jobs' do
        described_class.perform_now(inbox, user)

        expect(Conversation.where(inbox_id: inbox.id)).to be_empty
        expect(Message.where(inbox_id: inbox.id)).to be_empty
        expect(MailboxDraft.where(inbox_id: inbox.id)).to be_empty
      end

      it 'also removes an email saved by a sync that was still running' do
        job = described_class.new
        allow(job).to receive(:purge_heavy_associations).and_wrap_original do |original, object|
          original.call(object)
          create_webmail_thread(inbox: inbox)
        end

        job.perform(inbox, user)

        expect(Inbox.where(id: inbox.id)).to be_empty
        expect(Conversation.where(inbox_id: inbox.id)).to be_empty
        expect(Message.where(inbox_id: inbox.id)).to be_empty
      end

      it 'keeps the other inboxes of the account untouched' do
        described_class.perform_now(inbox, user)

        expect(other_inbox.reload).to be_present
        expect(kept_thread.reload.messages).not_to be_empty
        expect(MailboxDraft.where(inbox_id: other_inbox.id).count).to eq(1)
      end
    end

    context 'when object is heavy (Account)' do
      let!(:account) { create(:account) }
      let!(:inbox1) { create(:inbox, account: account) }
      let!(:inbox2) { create(:inbox, account: account) }

      before do
        create_list(:conversation, 2, account: account, inbox: inbox1)
        create_list(:conversation, 1, account: account, inbox: inbox2)
        ReportingEvent.create!(account: account, name: 'acct_metric', value: 2.5)
        ReportingEvent.create!(account: account, inbox: inbox1, name: 'acct_inbox_metric', value: 3.5)
      end

      it 'pre-deletes conversations, contacts, inboxes and reporting events and then destroys the account' do
        conv_ids = account.conversations.pluck(:id)
        contact_ids = account.contacts.pluck(:id)
        inbox_ids = account.inboxes.pluck(:id)
        re_ids = account.reporting_events.pluck(:id)

        described_class.perform_now(account)

        # Reload associations to ensure database state is current
        expect(Conversation.where(id: conv_ids).reload).to be_empty
        expect(Contact.where(id: contact_ids).reload).to be_empty
        expect(Inbox.where(id: inbox_ids).reload).to be_empty
        expect(ReportingEvent.where(id: re_ids).reload).to be_empty
        expect { account.reload }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end

    context 'when object is regular (Label)' do
      it 'just destroys the object' do
        label = create(:label)

        described_class.perform_now(label)

        expect { label.reload }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end

    context 'when an agent deletes a conversation' do
      it 'records the deletion in the account audit log with the agent and IP' do
        account = create(:account)
        user = create(:user, account: account, role: :administrator)
        conversation = create(:conversation, account: account)

        described_class.perform_now(conversation, user, '192.0.2.10')

        audit = Audited::Audit.find_by(auditable_type: 'Conversation', auditable_id: conversation.id)
        expect(audit).to have_attributes(action: 'destroy', user: user, remote_address: '192.0.2.10',
                                         associated_type: 'Account', associated_id: account.id)
        expect(audit.audited_changes).to eq('display_id' => conversation.display_id, 'inbox_id' => conversation.inbox_id)
      end
    end
  end
end
