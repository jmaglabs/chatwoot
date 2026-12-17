require 'rails_helper'

RSpec.describe MetaCapi::Sender do
  include_context 'with the Meta CAPI module on'

  let(:dataset) { create(:crm_meta_dataset) }
  let(:account) { dataset.account }
  let!(:connection) { create(:crm_meta_connection, :configured, account: account, enabled: true) }
  let(:event) { create(:crm_conversion_event, account: account, inbox: dataset.inbox) }
  let(:url) { 'https://graph.facebook.com/v27.0/111222333444/events' }

  def perform
    described_class.new(event).perform
  end

  describe 'when Meta accepts the event' do
    it 'sends the Business Messaging event and marks it sent' do
      sent = nil
      stub_request(:post, url).with(headers: { 'Authorization' => 'Bearer EAAtesttoken123' }) { |request| sent = JSON.parse(request.body) }
                              .to_return(status: 200, body: { events_received: 1, fbtrace_id: 'TRACE1' }.to_json)

      outcome = perform

      expect(outcome.state).to eq(:sent)
      expect(sent).not_to have_key('test_event_code')
      expect(sent['data'].sole).to include(
        'event_name' => 'LeadSubmitted', 'event_id' => event.event_id, 'event_time' => event.event_time.to_i,
        'action_source' => 'business_messaging', 'messaging_channel' => 'whatsapp',
        'user_data' => { 'whatsapp_business_account_id' => '123456789', 'ctwa_clid' => 'FAKE-CLID-123' }
      )
      expect(event.reload).to have_attributes(status: 'sent', attempts: 1, http_status: 200, fbtrace_id: 'TRACE1', test: false)
      expect(event.sent_at).to be_present
    end

    it 'writes the attempt to the Super Admin audit without the token' do
      stub_request(:post, url).to_return(status: 200, body: '{"events_received":1}')

      perform

      delivery = OutboundWebhookDelivery.find_by(delivery_id: "meta-capi-#{event.id}")
      expect(delivery).to have_attributes(kind: 'meta_capi', state: 'delivered', http_status: 200, account_id: account.id)
      expect(delivery.request_data.to_json).not_to include('EAAtesttoken123')
    end

    it 'sends with the test code while the test mode is on' do
      connection.update!(test_event_code: 'TEST42', test_mode: true)
      stub_request(:post, url).with(body: hash_including('test_event_code' => 'TEST42')).to_return(status: 200, body: '{}')

      perform

      expect(event.reload).to have_attributes(status: 'sent', test: true)
    end

    it 'clears an earlier alert' do
      connection.update!(alert_kind: 'send_failed', alerted_at: 1.hour.ago)
      stub_request(:post, url).to_return(status: 200, body: '{}')

      perform

      expect(connection.reload.alert_kind).to be_nil
    end
  end

  describe 'when something is missing' do
    it 'skips while the account module is off' do
      allow(MetaCapi::Gate).to receive(:module_on?).and_return(false)

      expect(perform.state).to eq(:skipped)
      expect(event.reload).to have_attributes(status: 'skipped', skip_reason: 'module_off')
    end

    it 'skips by default, even with a token and the terms accepted, and calls nobody' do
      allow(MetaCapi::Gate).to receive(:module_on?).and_call_original

      expect(perform.state).to eq(:skipped)
      expect(event.reload).to have_attributes(status: 'skipped', skip_reason: 'module_off')
      expect(a_request(:any, /graph\.facebook\.com/)).not_to have_been_made
    end

    it 'skips while the account sending is off' do
      connection.update!(enabled: false)

      perform

      expect(event.reload.skip_reason).to eq('disabled')
    end

    it 'skips with a refused token' do
      connection.update!(token_status: 'invalid')

      perform

      expect(event.reload.skip_reason).to eq('no_token')
    end

    it 'skips when the inbox has no dataset' do
      dataset.update!(dataset_id: nil)

      perform

      expect(event.reload.skip_reason).to eq('no_dataset')
    end

    it 'skips without an ad click' do
      event.update!(ctwa_clid: nil)

      perform

      expect(event.reload.skip_reason).to eq('no_click')
    end

    it 'skips a purchase without a value' do
      event.update!(meta_event: 'Purchase')

      perform

      expect(event.reload.skip_reason).to eq('no_value')
    end

    it 'expires an event older than 6 days and 20 hours' do
      event.update!(event_time: 6.days.ago - 21.hours)

      expect(perform.state).to eq(:expired)
      expect(event.reload.status).to eq('expired')
    end

    it 'never calls Meta in these cases' do
      event.update!(ctwa_clid: nil)

      perform

      expect(a_request(:any, /graph\.facebook\.com/)).not_to have_been_made
    end
  end

  describe 'when Meta refuses or does not answer' do
    it 'keeps a 5xx retryable without alerting' do
      stub_request(:post, url).to_return(status: 503, body: '{}')

      outcome = perform

      expect(outcome).to have_attributes(state: :failed, retry: true)
      expect(event.reload).to have_attributes(status: 'failed', retryable: true, http_status: 503)
      expect(connection.reload.alert_kind).to be_nil
    end

    it 'treats a timeout as retryable' do
      stub_request(:post, url).to_timeout

      expect(perform.retry).to be(true)
      expect(event.reload).to have_attributes(status: 'failed', retryable: true, http_status: nil)
      expect(event.error_message).to eq(CrmMetaConnection.error_text(:meta_unreachable))
    end

    it 'makes a 4xx final and alerts the admins' do
      stub_request(:post, url).to_return(status: 400, body: { error: { message: 'x', code: 100, error_subcode: 2_804_132 } }.to_json)

      expect { perform }.to have_enqueued_mail(AdministratorNotifications::MetaCapiMailer, :alert)

      expect(event.reload).to have_attributes(status: 'failed', retryable: false, error_code: 100, error_subcode: 2_804_132)
      expect(event.error_message).to eq(CrmMetaConnection.error_text(:dataset_not_linked))
      expect(connection.reload.alert_kind).to eq('send_failed')
    end

    it 'marks a refused token invalid and alerts the admins' do
      stub_request(:post, url).to_return(status: 401, body: { error: { message: 'Session expired', code: 190 } }.to_json)

      outcome = perform

      expect(outcome).to have_attributes(state: :failed, retry: false)
      expect(connection.reload).to have_attributes(token_status: 'invalid', alert_kind: 'token_invalid')
    end
  end

  it 'does nothing with an event another job is sending' do
    event.update!(status: 'sending')

    expect(perform.state).to eq(:busy)
    expect(a_request(:any, /graph\.facebook\.com/)).not_to have_been_made
  end
end
