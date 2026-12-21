require 'rails_helper'

describe Notification::PushNotificationService do
  let!(:account) { create(:account) }
  let!(:user) { create(:user, account: account) }
  let!(:notification) { create(:notification, user: user, account: user.accounts.first) }
  let(:fcm_double) { instance_double(FCM) }
  let(:fcm_service_double) { instance_double(Notification::FcmService, fcm_client: fcm_double) }

  describe '#perform' do
    context 'when the push server returns success' do
      before do
        allow(WebPush).to receive(:payload_send).and_return(true)
        allow(Rails.logger).to receive(:info)
        allow(Notification::FcmService).to receive(:new).and_return(fcm_service_double)
        allow(fcm_double).to receive(:send_v1).and_return({ body: { 'results': [] }.to_json })
        allow(GlobalConfigService).to receive(:load).with('FIREBASE_PROJECT_ID', nil).and_return('test_project_id')
        allow(GlobalConfigService).to receive(:load).with('FIREBASE_CREDENTIALS', nil).and_return('test_credentials')
      end

      it 'sends webpush notifications for webpush subscription' do
        with_modified_env VAPID_PUBLIC_KEY: 'test' do
          create(:notification_subscription, user: notification.user)

          described_class.new(notification: notification).perform
          expect(WebPush).to have_received(:payload_send)
          expect(Notification::FcmService).not_to have_received(:new)
          expect(Rails.logger).to have_received(:info).with("Browser push sent to #{user.email} with title #{notification.push_message_title}")
        end
      end

      context 'with a missed call' do
        include_context 'with Twilio voice encryption'

        it 'opens the call in Ligações' do
          conversation = create(:conversation, account: account, inbox: create(:channel_twilio_voice, account: account).inbox)
          call = create(:twilio_voice_call, inbox: conversation.inbox, conversation: conversation, status: 'missed')
          missed = create(:notification, notification_type: 'voice_call_missed', primary_actor: conversation, secondary_actor: call,
                                         user: user, account: account)
          user.notification_settings.find_by(account_id: account.id).update!(selected_push_flags: [:push_voice_call_missed])

          with_modified_env VAPID_PUBLIC_KEY: 'test', FRONTEND_URL: 'https://chat.example.com' do
            create(:notification_subscription, :browser_push, user: user)

            described_class.new(notification: missed).perform
            expect(WebPush).to have_received(:payload_send) do |payload|
              expect(JSON.parse(payload[:message])).to include(
                'url' => "https://chat.example.com/app/accounts/#{account.id}/calls?search=%23#{call.display_id}"
              )
            end
          end
        end
      end

      it 'skips and removes a webpush subscription with an unsupported endpoint' do
        with_modified_env VAPID_PUBLIC_KEY: 'test' do
          subscription = create(:notification_subscription, user: notification.user)
          subscription.update_columns(subscription_attributes: { endpoint: 'https://example.com/push', auth: 'test' }) # rubocop:disable Rails/SkipsModelValidations

          described_class.new(notification: notification).perform
          expect(WebPush).not_to have_received(:payload_send)
          expect(NotificationSubscription.exists?(subscription.id)).to be(false)
        end
      end

      it 'sends a fcm notification for firebase subscription' do
        with_modified_env ENABLE_PUSH_RELAY_SERVER: 'false' do
          create(:notification_subscription, user: notification.user, subscription_type: 'fcm')

          described_class.new(notification: notification).perform
          expect(Notification::FcmService).to have_received(:new)
          expect(fcm_double).to have_received(:send_v1)
          expect(WebPush).not_to have_received(:payload_send)
          expect(Rails.logger).to have_received(:info).with("FCM push sent to #{user.email} with title #{notification.push_message_title}")
        end
      end
    end
  end

  context 'when the push server returns error' do
    it 'sends webpush notifications for webpush subscription' do
      with_modified_env VAPID_PUBLIC_KEY: 'test' do
        mock_response = instance_double(Net::HTTPResponse, body: 'Subscription is invalid')
        mock_host = 'fcm.googleapis.com'

        allow(WebPush).to receive(:payload_send).and_raise(WebPush::InvalidSubscription.new(mock_response, mock_host))
        allow(Rails.logger).to receive(:info)

        create(:notification_subscription, :browser_push, user: notification.user)

        expect(Rails.logger).to receive(:info) do |message|
          expect(message).to include('WebPush subscription expired:')
        end

        described_class.new(notification: notification).perform
      end
    end
  end
end
