require 'rails_helper'

# Meta answers are simulated: no request leaves the test.
describe Whatsapp::VoiceCalls::Permission do
  subject(:payload) { described_class.new(conversation: conversation, channel: channel, identifier: '5511999990000').payload }

  let(:account) { create(:account) }
  let(:channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end
  let(:inbox) { channel.inbox }
  let(:contact) { create(:contact, account: account) }
  let(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: inbox, source_id: '5511999990000') }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: contact_inbox) }
  let(:permissions_url) { "https://graph.facebook.com/v23.0/#{channel.provider_config['phone_number_id']}/call_permissions" }
  let(:request_limits) do
    [{ time_period: 'PT24H', max_allowed: 1, current_usage: 0 }, { time_period: 'P7D', max_allowed: 2, current_usage: 1 }]
  end

  def stub_meta(permission:, can_call:, can_request: true, limits: request_limits)
    stub_request(:get, permissions_url).with(query: { 'user_wa_id' => '5511999990000' }).to_return(
      status: 200, headers: { 'Content-Type' => 'application/json' },
      body: { messaging_product: 'whatsapp', permission: permission,
              actions: [{ action_name: 'start_call', can_perform_action: can_call, limits: [] },
                        { action_name: 'send_call_permission_request', can_perform_action: can_request, limits: limits }] }.to_json
    )
  end

  def stub_meta_error(code:, status: 400)
    stub_request(:get, permissions_url).with(query: hash_including({})).to_return(
      status: status, headers: { 'Content-Type' => 'application/json' },
      body: { error: { message: 'Meta says no', code: code } }.to_json
    )
  end

  def create_reply(state: 'accepted', permanent: false, expires_at: 3.days.from_now.to_i, at: 1.hour.ago)
    conversation.messages.create!(
      account: account, inbox: inbox, message_type: :activity, content: 'reply', created_at: at,
      content_attributes: { 'whatsapp_call_permission' => { 'type' => 'reply', 'state' => state, 'permanent' => permanent,
                                                            'expires_at' => expires_at, 'responded_at' => at.to_i } }
    )
  end

  def create_request(at:, status: :sent)
    conversation.messages.create!(
      account: account, inbox: inbox, message_type: :outgoing, content: 'Podemos ligar?', created_at: at, status: status,
      content_attributes: { 'whatsapp_call_permission' => { 'type' => 'request', 'state' => 'pending' } }
    )
  end

  context 'when Meta answers' do
    it 'lets the agent call with a temporary permission and shows until when' do
      stub_meta(permission: { status: 'temporary', expiration_time: 1_767_225_600 }, can_call: true)

      expect(payload[:permission]).to include(status: 'temporary', expires_at: 1_767_225_600, source: 'meta')
      expect(payload[:permission][:checked_at]).to be_within(5).of(Time.zone.now.to_i)
      expect(payload[:can_start_call]).to be(true)
      expect(payload[:history_permission]).to be_nil
    end

    it 'lets the agent call with a permanent permission' do
      stub_meta(permission: { status: 'permanent' }, can_call: true, can_request: false)

      expect(payload[:permission]).to include(status: 'permanent', expires_at: nil)
      expect(payload).to include(can_start_call: true, can_request_permission: false)
    end

    it 'reads the old `expiration` field and falls back to the expiry of the reply' do
      stub_meta(permission: { status: 'temporary', expiration: 1_767_000_000 }, can_call: true)
      expect(payload[:permission][:expires_at]).to eq(1_767_000_000)

      expiry = 2.days.from_now.to_i
      create_reply(expires_at: expiry)
      stub_meta(permission: { status: 'temporary' }, can_call: true)
      expect(described_class.new(conversation: conversation, channel: channel, identifier: '5511999990000').payload[:permission][:expires_at])
        .to eq(expiry)
    end

    it 'does not let the agent call without permission' do
      stub_meta(permission: { status: 'no_permission' }, can_call: false)

      expect(payload[:permission][:status]).to eq('no_permission')
      expect(payload).to include(can_start_call: false, can_request_permission: true)
    end

    it 'warns when the history says yes but Meta says the permission is gone' do
      create_reply(permanent: true, expires_at: nil)
      stub_meta(permission: { status: 'no_permission' }, can_call: false)

      expect(payload[:history_permission]).to include(status: 'permanent')
      expect(payload[:can_start_call]).to be(false)
    end

    it 'ignores an expired or refused answer of the history' do
      create_reply(expires_at: 1.day.ago.to_i)
      stub_meta(permission: { status: 'no_permission' }, can_call: false)
      expect(payload[:history_permission]).to be_nil

      create_reply(state: 'rejected', expires_at: nil, at: 1.minute.ago)
      expect(described_class.new(conversation: conversation, channel: channel, identifier: '5511999990000').payload[:history_permission])
        .to be_nil
    end

    it 'shows the request limits of Meta' do
      stub_meta(permission: { status: 'no_permission' }, can_call: false, can_request: false,
                limits: [{ time_period: 'PT24H', max_allowed: 1, current_usage: 1, limit_expiration_time: 1_767_100_000 },
                         { time_period: 'P7D', max_allowed: 2, current_usage: 1 }])

      expect(payload[:can_request_permission]).to be(false)
      expect(payload[:request_limits]).to contain_exactly(
        { period: 'day', used: 1, max: 1, resets_at: 1_767_100_000, source: 'meta' },
        { period: 'week', used: 1, max: 2, resets_at: nil, source: 'meta' }
      )
    end

    it 'counts the requests sent here when Meta gives no limits' do
      create_request(at: 2.hours.ago)
      create_request(at: 3.days.ago)
      create_request(at: 1.hour.ago, status: :failed)
      stub_meta(permission: { status: 'no_permission' }, can_call: false, can_request: false, limits: [])

      day = payload[:request_limits].find { |limit| limit[:period] == 'day' }
      week = payload[:request_limits].find { |limit| limit[:period] == 'week' }
      expect(day).to include(used: 1, max: 1, source: 'history')
      expect(day[:resets_at]).to be_within(5).of(22.hours.from_now.to_i)
      expect(week).to include(used: 2, max: 2)
    end

    it 'keeps the answer for a minute and asks again after forget' do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      stub = stub_meta(permission: { status: 'no_permission' }, can_call: false)

      2.times { described_class.new(conversation: conversation, channel: channel, identifier: '5511999990000').payload }
      expect(stub).to have_been_requested.once

      described_class.forget(channel, '5511999990000')
      described_class.new(conversation: conversation, channel: channel, identifier: '5511999990000').payload
      expect(stub).to have_been_requested.twice
    end
  end

  context 'when Meta does not answer' do
    it 'uses a still valid answer of the customer and lets the agent try' do
      expiry = 2.days.from_now.to_i
      create_reply(expires_at: expiry)
      stub_request(:get, permissions_url).with(query: hash_including({})).to_timeout

      expect(payload[:permission]).to include(status: 'temporary', expires_at: expiry, source: 'history')
      expect(payload[:can_start_call]).to be(true)
      expect(payload[:meta_error]).to eq(I18n.t('whatsapp_voice_calls.meta_errors.code_network'))
    end

    it 'does not cache errors' do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      stub = stub_meta_error(code: 613, status: 429)

      2.times { described_class.new(conversation: conversation, channel: channel, identifier: '5511999990000').payload }
      expect(stub).to have_been_requested.twice
    end

    it 'explains a Meta refusal in the account language and does not let the agent call' do
      account.update!(locale: 'pt_BR')
      create_reply(permanent: true, expires_at: nil)
      stub_meta_error(code: 138_000)

      expect(payload[:meta_error]).to eq(I18n.t('whatsapp_voice_calls.meta_errors.code_138000', locale: :pt_BR))
      expect(payload[:meta_error_code]).to eq(138_000)
      expect(payload[:can_start_call]).to be(false)
    end

    it 'keeps the Meta text for unknown errors' do
      stub_meta_error(code: 1)
      expect(payload[:meta_error]).to eq('Meta says no')
    end
  end
end
