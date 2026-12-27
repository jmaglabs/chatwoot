require 'rails_helper'

RSpec.describe TwilioVoice::Ai::Setup do
  include_context 'with Twilio voice encryption'

  let(:account) { create(:account) }
  let(:channel) { create(:channel_twilio_voice, account: account) }
  let(:agent) { create(:crm_ai_agent, account: account, name: 'Sofia', instructions: 'Atenda a Loja Exemplo.') }
  let(:key) { instance_double(CrmAiProviderKey, api_key: 'fixture-openai-key', api_base_url: nil) }
  let(:setup) { described_class.new(channel: channel) }

  before do
    create(:crm_ai_setting, :active, account: account)
    CrmAiAgentInbox.create!(crm_ai_agent: agent, inbox: channel.inbox)
    allow(Crm::Ai::AccountProvider).to receive(:key_for).with(account, 'openai', any_args).and_return(key)
  end

  it 'answers with the agent linked to the inbox when everything is on' do
    expect(setup.problem).to be_nil
    expect(setup.agent).to eq(agent)
    expect([setup.api_key, setup.model, setup.voice, setup.language]).to eq(['fixture-openai-key', 'gpt-realtime-2.1-mini', 'marin', 'pt-BR'])
  end

  it 'uses the agent chosen in "Quem atende" of the inbox, the only place to choose it' do
    other = create(:crm_ai_agent, account: account, name: 'Bruno')
    CrmAiAgentInbox.where(inbox_id: channel.inbox.id).delete_all
    CrmAiAgentInbox.create!(crm_ai_agent: other, inbox: channel.inbox)

    expect(described_class.new(channel: channel.reload).agent).to eq(other)
  end

  it 'does not answer when "Quem atende" is "Nenhum", also with the old switch saved on' do
    CrmAiAgentInbox.where(inbox_id: channel.inbox.id).delete_all
    channel.update_columns(ai_voice_settings: { 'enabled' => true, 'agent_id' => agent.id }) # rubocop:disable Rails/SkipsModelValidations

    expect(described_class.new(channel: channel.reload).problem).to eq('disabled')
  end

  it 'says why the AI does not answer' do
    expect(described_class.new(channel: build(:channel_twilio_voice, account: account)).problem).to eq('disabled')

    agent.update_columns(enabled: false) # rubocop:disable Rails/SkipsModelValidations
    expect(described_class.new(channel: channel).problem).to eq('no_agent')

    agent.update_columns(enabled: true) # rubocop:disable Rails/SkipsModelValidations
    allow(Crm::Ai::AccountProvider).to receive(:key_for).and_return(nil)
    expect(described_class.new(channel: channel).problem).to eq('no_key')

    allow(Crm::Ai::AccountProvider).to receive(:key_for).and_return(instance_double(CrmAiProviderKey, api_key: 'k', api_base_url: 'https://proxy.example'))
    expect(described_class.new(channel: channel).problem).to eq('custom_endpoint')

    CrmAiSetting.for(account).update!(enabled: false)
    expect(described_class.new(channel: channel).problem).to eq('ai_off')
  end

  it 'does not answer a conversation that is already with people' do
    conversation = create(:conversation, account: account, inbox: channel.inbox)
    CrmAiHandoff.create!(account_id: account.id, conversation: conversation, crm_ai_agent: agent, reason: 'customer_asked', status: 'open')

    expect(described_class.new(channel: channel, conversation: conversation).problem).to eq('handed_off')
  end

  it 'never answers a contact with the AI blocked, also to take a message' do
    conversation = create(:conversation, account: account, inbox: channel.inbox)
    CrmContactAiBlock.block!(conversation.contact)

    expect(described_class.new(channel: channel, conversation: conversation).problem).to eq('contact_ai_blocked')
    expect(described_class.new(channel: channel, conversation: conversation, mode: described_class::MESSAGE_MODE).problem)
      .to eq('contact_ai_blocked')
    expect(described_class.new(channel: channel, conversation: create(:conversation, account: account, inbox: channel.inbox)).problem).to be_nil
  end

  it 'refuses a call that the monthly budget cannot pay' do
    allow(Crm::Ai::Budget).to receive(:new).with(account).and_return(instance_double(Crm::Ai::Budget, allowed?: false))

    expect(setup.problem).to eq('over_budget')
  end

  it 'builds voice instructions with the agent, the rules and the tools' do
    expect(setup.instructions).to include('You are Sofia', 'Brazilian Portuguese', 'This is a voice call', 'transfer_to_human',
                                          'end_call', '## Now', 'Atenda a Loja Exemplo.')
    expect(setup.tools.pluck(:name)).to eq(%w[transfer_to_human end_call])
  end

  describe 'taking a message after a transfer nobody answered' do
    let(:conversation) { create(:conversation, account: account, inbox: channel.inbox) }
    let(:message_setup) { described_class.new(channel: channel, conversation: conversation, mode: described_class::MESSAGE_MODE) }

    before do
      conversation.contact.update!(phone_number: '+5511999990001')
      CrmAiHandoff.create!(account_id: account.id, conversation: conversation, crm_ai_agent: agent, reason: 'customer_asked', status: 'open')
      channel.update!(ai_voice_settings: { greeting: 'Olá, aqui é a Sofia.' })
    end

    it 'answers the conversation it passed on, with only the message rules and the end tool' do
      expect(message_setup).to be_message
      expect(message_setup.problem).to be_nil
      expect(message_setup.greeting).to be_nil
      expect(message_setup.instructions).to include('Nobody of the team could answer', 'calling from +5511999990001')
      expect(message_setup.instructions).not_to include('transfer_to_human')
      expect(message_setup.tools.pluck(:name)).to eq(%w[end_call])
    end
  end
end
