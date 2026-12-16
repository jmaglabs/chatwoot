require 'rails_helper'

describe Email::SendOnEmailService do
  let(:account) { create(:account) }
  let(:email_channel) { create(:channel_email, account: account) }
  let(:inbox) { create(:inbox, account: account, channel: email_channel) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:message) { create(:message, conversation: conversation, message_type: 'outgoing') }
  let(:service) { described_class.new(message: message) }

  describe '#perform with a forwarded email', type: :mailer do
    let(:agent) { create(:user, account: account) }
    let(:mailer) { ConversationReplyMailer.new }
    let(:conversation) do
      create(:conversation, account: account, inbox: inbox, additional_attributes: { 'mail_subject' => 'Order #42' })
    end
    let(:forwarded_message) { create(:message, conversation: conversation, message_type: 'incoming') }
    let(:forwarded_attachment) do
      attachment = forwarded_message.attachments.new(account_id: account.id, file_type: :image)
      attachment.file.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
      attachment.save!
      attachment
    end
    let(:params) do
      ActionController::Parameters.new(
        content: 'Please handle this',
        to_emails: 'vendor@example.com',
        cc_emails: 'ops@example.com',
        bcc_emails: 'audit@example.com',
        email_html_content: '<p>Please handle this</p><p>Edited body</p>',
        content_attributes: { forwarded_message_id: forwarded_message.id }.to_json,
        forwarded_attachment_ids: [forwarded_attachment.id]
      )
    end
    let(:message) { Messages::MessageBuilder.new(agent, conversation, params).perform }

    before do
      allow(ConversationReplyMailer).to receive(:new).and_return(mailer)
      allow(mailer).to receive(:smtp_config_set_or_development?).and_return(true)
    end

    it 'delivers the forward to the new recipient as a fresh thread' do
      expect { service.perform }.to change { ActionMailer::Base.deliveries.count }.by(1)

      mail = ActionMailer::Base.deliveries.last
      expect(mail.to).to eq(['vendor@example.com'])
      expect(mail.cc).to eq(['ops@example.com'])
      expect(mail.bcc).to eq(['audit@example.com'])
      expect(mail.subject).to eq('Fwd: Order #42')
      expect(mail.in_reply_to).to be_nil
      expect(mail.references).to be_nil
    end

    it 'sends the edited body with the original attachment and records the source id' do
      service.perform

      mail = ActionMailer::Base.deliveries.last
      expect(mail.html_part.decoded).to include('<p>Please handle this</p><p>Edited body</p>')
      expect(mail.attachments.map(&:filename)).to eq(['avatar.png'])
      expect(message.reload.source_id).to eq(mail.message_id)
    end
  end

  describe '#perform' do
    let(:mailer_context) { instance_double(ConversationReplyMailer) }
    let(:delivery) { instance_double(ActionMailer::MessageDelivery) }
    let(:email_message) { instance_double(Mail::Message) }

    before do
      allow(ConversationReplyMailer).to receive(:with).with(account: message.account).and_return(mailer_context)
    end

    context 'when message is email notifiable' do
      before do
        allow(mailer_context).to receive(:email_reply).with(message).and_return(delivery)
        allow(delivery).to receive(:deliver_now).and_return(email_message)
        allow(email_message).to receive(:message_id).and_return(
          "conversation/#{conversation.uuid}/messages/" \
          "#{message.id}@#{conversation.account.domain}"
        )
      end

      it 'sends email via ConversationReplyMailer' do
        service.perform

        expect(ConversationReplyMailer).to have_received(:with).with(account: message.account)
        expect(mailer_context).to have_received(:email_reply).with(message)
        expect(delivery).to have_received(:deliver_now)
      end

      it 'updates message source id on success' do
        service.perform

        expect(message.reload.source_id).to eq("conversation/#{conversation.uuid}/messages/#{message.id}@#{conversation.account.domain}")
      end
    end

    context 'when message is not email notifiable' do
      let(:message) { create(:message, conversation: conversation, message_type: 'incoming') }

      before do
        allow(mailer_context).to receive(:email_reply)
      end

      it 'does not send email' do
        service.perform

        expect(ConversationReplyMailer).not_to have_received(:with)
        expect(mailer_context).not_to have_received(:email_reply)
      end
    end

    context 'when an error occurs' do
      let(:error_message) { 'SMTP connection failed' }
      let(:error) { StandardError.new(error_message) }
      let(:exception_tracker) { instance_double(ChatwootExceptionTracker, capture_exception: true) }
      let(:status_service) { instance_double(Messages::StatusUpdateService, perform: true) }

      before do
        allow(mailer_context).to receive(:email_reply).with(message).and_return(delivery)
        allow(delivery).to receive(:deliver_now).and_raise(error)
        allow(ChatwootExceptionTracker).to receive(:new).and_return(exception_tracker)
      end

      it 'captures the exception' do
        expect(ChatwootExceptionTracker).to receive(:new).with(error, account: message.account)

        service.perform
      end

      it 'updates message status to failed' do
        service.perform

        expect(message.reload.status).to eq('failed')
        expect(message.reload.external_error).to eq("StandardError: #{error_message}")
      end
    end

    context 'when the SMTP server echoes the password back' do
      let(:email_channel) { create(:channel_email, account: account, smtp_enabled: true, smtp_password: 'super-secret-pw') }
      let(:exception_tracker) { instance_double(ChatwootExceptionTracker, capture_exception: true) }

      before do
        allow(mailer_context).to receive(:email_reply).with(message).and_return(delivery)
        allow(delivery).to receive(:deliver_now)
          .and_raise(Net::SMTPAuthenticationError.new('535 5.7.8 bad credentials for super-secret-pw'))
        allow(ChatwootExceptionTracker).to receive(:new).and_return(exception_tracker)
      end

      it 'saves the error without the password' do
        service.perform

        error = message.reload.external_error
        expect(message.status).to eq('failed')
        expect(error).to include('Net::SMTPAuthenticationError', '535 5.7.8')
        expect(error).not_to include('super-secret-pw')
      end
    end

    context 'when there is no SMTP to send with' do
      before do
        allow(mailer_context).to receive(:email_reply).with(message).and_return(delivery)
        allow(delivery).to receive(:deliver_now).and_return(nil)
      end

      it 'marks the message as failed with a clear error' do
        service.perform

        expect(message.reload.status).to eq('failed')
        expect(message.external_error).to eq(described_class::SMTP_NOT_CONFIGURED_ERROR)
        expect(message.source_id).to be_nil
      end
    end
  end

  describe '#perform when the mailer swallows an SMTP error' do
    let(:mailer_context) { instance_double(ConversationReplyMailer) }
    let(:delivery) { instance_double(ActionMailer::MessageDelivery) }

    before do
      allow(ConversationReplyMailer).to receive(:with).with(account: message.account).and_return(mailer_context)
      allow(mailer_context).to receive(:email_reply).with(message).and_return(delivery)
      allow(delivery).to receive(:deliver_now).and_return(true)
    end

    it 'marks the message as failed' do
      service.perform

      expect(message.reload.status).to eq('failed')
      expect(message.external_error).to eq(described_class::SMTP_REFUSED_ERROR)
    end
  end

  describe '#perform without any SMTP configured', type: :mailer do
    let(:email_channel) { create(:channel_email, account: account, smtp_enabled: false) }

    it 'marks the message as failed instead of leaving it as sent' do
      with_modified_env SMTP_ADDRESS: nil do
        service.perform
      end

      expect(message.reload.status).to eq('failed')
      expect(message.external_error).to eq(described_class::SMTP_NOT_CONFIGURED_ERROR)
    end
  end
end
