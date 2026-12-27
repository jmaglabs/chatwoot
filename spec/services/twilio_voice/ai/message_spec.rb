require 'rails_helper'

RSpec.describe TwilioVoice::Ai::Message do
  include_context 'with Twilio voice encryption'

  let(:account) { create(:account) }
  let(:channel) { create(:channel_twilio_voice, account: account, ring_seconds: 20) }
  let(:agent) { create(:crm_ai_agent, account: account, name: 'Sofia') }
  let(:conversation) { create(:conversation, account: account, inbox: channel.inbox) }
  let(:calls_url) { "https://api.twilio.com/2010-04-01/Accounts/#{channel.account_sid}/Calls" }
  let(:call) do
    create(:twilio_voice_call, inbox: channel.inbox, conversation: conversation, contact: conversation.contact, status: 'ringing',
                               provider_call_id: 'CAmsg', customer_call_sid: 'CAmsg',
                               details: { 'ai' => { 'state' => 'finished', 'outcome' => 'handoff', 'summary' => 'Quer o pedido 12.',
                                                    'agent_id' => agent.id, 'started_at' => 2.minutes.ago.to_i,
                                                    'handed_off_at' => 25.seconds.ago.to_i } })
  end

  before do
    create(:crm_ai_setting, :active, account: account)
    CrmAiAgentInbox.create!(crm_ai_agent: agent, inbox: channel.inbox)
    allow(Crm::Ai::AccountProvider).to receive(:key_for).and_return(instance_double(CrmAiProviderKey, api_key: 'fixture-openai-key',
                                                                                                      api_base_url: nil))
  end

  it 'takes the call back to the AI stream and keeps the first part of the call' do
    redirect = stub_request(:post, "#{calls_url}/CAmsg.json")
               .with { |request| URI.decode_www_form(request.body).to_h['Twiml'].to_s.include?('<Stream') }
               .to_return(status: 200, body: { sid: 'CAmsg' }.to_json)

    expect(described_class.new(call).start!).to be(true)

    expect(redirect).to have_been_requested
    expect(call.reload).to have_attributes(status: 'in_progress', agent_id: nil, answered_at: nil)
    expect(call.details['ai']).to include('state' => 'answering', 'mode' => 'message', 'agent_name' => 'Sofia',
                                          'handed_off_at' => call.details.dig('ai', 'handed_off_at'))
    expect(call.details.dig('ai', 'first')).to include('outcome' => 'handoff', 'summary' => 'Quer o pedido 12.')
    expect(call).to be_ai_message
    expect(call).not_to be_answered_by_ai
  end

  it 'does nothing when the inbox does not take messages, the AI cannot answer or the call was not passed on by the AI' do
    channel.update!(ai_voice_settings: { take_message: false })
    expect(described_class.new(call).start!).to be(false)

    channel.update!(ai_voice_settings: { take_message: true })
    CrmAiSetting.for(account).update!(enabled: false)
    expect(described_class.new(call.reload).start!).to be(false)

    CrmAiSetting.for(account).update!(enabled: true)
    plain = create(:twilio_voice_call, inbox: channel.inbox, status: 'ringing', customer_call_sid: 'CAplain')
    expect(described_class.new(plain).start!).to be(false)
    expect(call.reload.status).to eq('ringing')
  end

  it 'takes a message only once per call' do
    call.update!(details: call.details.deep_merge('ai' => { 'mode' => 'message' }))

    expect(described_class.new(call).start!).to be(false)
  end

  it 'gives up when Twilio refuses the update, so the call ends as missed' do
    stub_request(:post, "#{calls_url}/CAmsg.json").to_return(status: 404, body: { code: 20_404, message: 'Not found' }.to_json)

    expect(described_class.new(call).start!).to be(false)
  end
end
