require 'rails_helper'

# What the people with the conversation open see while the AI answers (Crm::AiAgents::Activity).
RSpec.describe Crm::AiAgents::Responder do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:human) { create(:user, account: account, role: :agent) }
  let(:outsider) { create(:user, account: account, role: :agent) }
  let!(:agent) do
    create(:crm_ai_agent, account: account, name: 'Luna').tap { |item| item.crm_ai_agent_inboxes.create!(inbox: inbox) }
  end
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:states) { [] }

  before do
    create(:inbox_member, inbox: inbox, user: human)
    outsider
    allow(Crm::Ai::Client).to receive(:new).and_return(client)
    allow(ActionCable.server).to receive(:broadcast).and_call_original
    allow(ActionCable.server).to receive(:broadcast).with(anything, hash_including(event: Crm::AiAgents::Activity::EVENT)) do |token, payload|
      states << [token, payload[:data][:activity]&.slice(:state, :tool, :agent_name)]
    end
  end

  def customer_says(text)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                     sender: conversation.contact, content: text)
  end

  def success(content)
    Crm::Ai::Result.success(content: content, tool_calls: [], usage: nil)
  end

  def seen_by(token)
    states.select { |item| item.first == token }.map(&:last)
  end

  it 'shows the team reading, typing and then nothing, and never the contact or people outside the inbox' do
    allow(client).to receive(:chat) do
      expect(Crm::AiAgents::Activity.current(conversation)).to include('state' => 'typing', 'agent_name' => 'Luna')
      success('Abrimos às 9h.')
    end

    perform_enqueued_jobs(only: Crm::OutboundDeliveryJob) { described_class.new(customer_says('Que horas abrem?')).perform }

    expect(seen_by(human.pubsub_token)).to eq([{ state: 'reading', agent_name: 'Luna' }, { state: 'typing', agent_name: 'Luna' }, nil])
    expect(seen_by(outsider.pubsub_token)).to be_empty
    expect(seen_by(conversation.contact_inbox.pubsub_token)).to be_empty
    expect(Crm::AiAgents::Activity.current(conversation)).to be_nil
  end

  it 'clears the notice when the provider fails and a person takes over' do
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('provider_error', usage: nil))

    described_class.new(customer_says('Oi')).perform

    expect(seen_by(human.pubsub_token).last).to be_nil
    expect(Crm::AiAgents::Activity.current(conversation)).to be_nil
  end

  it 'clears the notice even when the turn raises' do
    allow(client).to receive(:chat).and_raise(StandardError, 'boom')

    expect { described_class.new(customer_says('Oi')).perform }.to raise_error(StandardError)
    expect(seen_by(human.pubsub_token).last).to be_nil
  end

  it 'shows nothing when the AI does not answer (a person is assigned)' do
    conversation.update!(assignee: human)

    described_class.new(customer_says('Oi')).perform

    expect(states).to be_empty
  end

  it 'keeps typing until the queued answer goes out (send delays), at most 60 s' do
    allow(client).to receive(:chat).and_return(success('Já te respondo.'))
    later = 20.seconds.from_now
    allow(Crm::AiAgents).to receive(:send_to_customer).and_return([instance_double(CrmOutboundMessage, queued?: true, scheduled_at: later)])

    freeze_time { described_class.new(customer_says('Oi')).perform }

    expect(seen_by(human.pubsub_token).last).to eq(state: 'typing', agent_name: 'Luna')
    expect(Crm::AiAgents::Activity.current(conversation)).to be_present
  end

  describe 'with a tool of another system' do
    include_context 'with CRM AI account key encryption'

    let(:tool) { create(:crm_ai_tool, account: account, name: 'Consultar pedido') }

    before do
      allow(Resolv).to receive(:getaddresses).and_call_original
      allow(Resolv).to receive(:getaddresses).with('api.example.com').and_return(['93.184.216.34'])
      agent.update!(tool_choices: [{ tool_id: tool.id, mode: 'read' }])
      stub_request(:get, 'https://api.example.com/orders/A1').to_return(status: 200, body: '{"status":"enviado"}',
                                                                        headers: { 'Content-Type' => 'application/json' })
    end

    it 'tells which tool the AI is using, then typing again' do
      allow(client).to receive(:chat) do |args|
        args[:tools].find { |item| item.respond_to?(:record) }.execute(order_id: 'A1')
        success('Seu pedido foi enviado.')
      end

      perform_enqueued_jobs(only: Crm::OutboundDeliveryJob) { described_class.new(customer_says('Cadê meu pedido A1?')).perform }

      expect(seen_by(human.pubsub_token)).to eq([{ state: 'reading', agent_name: 'Luna' }, { state: 'typing', agent_name: 'Luna' },
                                                 { state: 'tool', tool: 'Consultar pedido', agent_name: 'Luna' },
                                                 { state: 'typing', agent_name: 'Luna' }, nil])
    end
  end

  describe '"typing…" for the customer (Crm::AiAgents::CustomerTyping)' do
    let(:typing) { instance_double(Crm::AiAgents::CustomerTyping, start: true, stop: true) }

    before { allow(Crm::AiAgents::CustomerTyping).to receive(:new).with(conversation).and_return(typing) }

    it 'starts before the model writes and lets the reply end it' do
      allow(client).to receive(:chat) do
        expect(typing).to have_received(:start).once
        success('Abrimos às 9h.')
      end

      described_class.new(customer_says('Que horas abrem?')).perform

      expect(typing).not_to have_received(:stop)
    end

    it 'stops it when nothing goes out to the customer' do
      allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('provider_error', usage: nil))

      described_class.new(customer_says('Oi')).perform

      expect(typing).to have_received(:stop).once
    end

    it 'never starts when the AI does not answer' do
      conversation.update!(assignee: human)

      described_class.new(customer_says('Oi')).perform

      expect(typing).not_to have_received(:start)
    end
  end
end
