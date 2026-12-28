require 'rails_helper'

RSpec.describe Crm::SupportCases do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: nil) }
  let(:person) { create(:user, account: account, role: :agent, name: 'Ana') }
  let!(:agent) do
    create(:crm_ai_agent, account: account, name: 'Luna', handoff_message: 'Vou chamar uma pessoa.').tap do |item|
      item.crm_ai_agent_inboxes.create!(inbox: inbox)
    end
  end
  let(:support_case) { SupportCase.create!(conversation: conversation, title: 'Nota fiscal', details: 'Pediu a segunda via') }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:answer) { Crm::Ai::Result.success(content: 'Sua segunda via foi emitida.', usage: nil) }

  before do
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, sender: conversation.contact,
                     content: 'Preciso da segunda via')
    clear_enqueued_jobs
    allow(Crm::Ai::Client).to receive(:new).and_return(client)
    allow(client).to receive(:chat).and_return(answer)
  end

  def reply(outcome = 'done', content = 'Segunda via emitida. Interno: erro do fulano.', token: nil, target: support_case)
    Crm::SupportCases::Reply.new(support_case: target, user: person, outcome: outcome, content: content, request_token: token).perform
  end

  # The reply job queues the bubbles, and each bubble has a job of its own.
  def deliver
    3.times { perform_enqueued_jobs(only: [Crm::SupportCases::ReplyJob, Crm::OutboundDeliveryJob]) }
    support_case.reload
  end

  def sent_to_customer
    conversation.messages.outgoing.where(private: false).pluck(:content)
  end

  def notes
    conversation.messages.where(private: true).pluck(:content)
  end

  def last_event
    support_case.events.reload.last
  end

  describe 'done' do
    it 'tells the customer in the words of the AI, as the agent, and only then closes the case' do
      reply
      expect(support_case.reload).to have_attributes(status: 'acknowledged', waiting_on: 'delivery', acknowledged_by: person, resolved_at: nil)

      deliver
      expect(sent_to_customer).to eq(['Sua segunda via foi emitida.'])
      expect(support_case).to have_attributes(status: 'resolved', outcome: 'done', waiting_on: nil, resolved_by: person,
                                              resolution: 'Segunda via emitida. Interno: erro do fulano.')
      message = conversation.messages.outgoing.last
      expect(message.sender).to eq(agent.agent_bot)
      expect(last_event).to have_attributes(delivery_status: 'sent', message: message, customer_text: message.content)
      expect(last_event.delivered_at).to be_present
      expect(Crm::Ai::Client).to have_received(:new).with(hash_including(account: account, source: agent, agent: agent))
    end

    it 'knows the company memory when it writes' do
      create(:crm_company_memory, account: account, content: 'Tratamos o cliente por você.')
      reply
      deliver

      expect(client).to have_received(:chat).with(hash_including(system: include('Tratamos o cliente por você.')))
    end

    it 'writes the answer of the team again, as facts, in the tone of the agent and with the knowledge base' do
      create(:crm_knowledge_item, account: account, title: 'Segunda via', content: 'A segunda via chega por e-mail em até 1 hora.')
      agent.update!(instructions: 'Trate o cliente por você.')
      reply('done', 'Segunda via emitida. Link: https://exemplo.com/nota')
      deliver

      args = nil
      expect(client).to have_received(:chat) { |**received| args = received }
      expect(args[:system]).to include('notes for you, not as a message to copy', 'never repeat the text of your team word for word',
                                       'links, phone numbers and other data exactly as written', 'Go back to what the customer asked',
                                       'End by offering more help', Crm::AiAgents::GuidanceWriting::PLAIN_FORMAT,
                                       'Trate o cliente por você.', 'A segunda via chega por e-mail em até 1 hora.')
      expect(args[:system]).not_to include('https://exemplo.com/nota')
      expect(args[:prompt]).to include("What the team wrote:\nSegunda via emitida. Link: https://exemplo.com/nota")
      expect(args[:max_tokens]).to eq(Crm::SupportCases::CustomerMessage::MAX_TOKENS)
      steps = CrmAiRun.find_by!(kind: CrmAiRun::CASE_REPLY).steps.map { |step| step['type'] }
      expect(steps).to include('context', 'model', 'reply')
    end

    it 'sends once on a double click, a repeated request and a repeated job' do
      reply(token: 'click-1')
      reply(token: 'click-1')
      expect { reply(token: 'click-2') }.to raise_error(Crm::SupportCases::Reply::Refused)
      event = last_event
      deliver
      Crm::SupportCases::ReplyJob.perform_now(event.id)
      deliver
      reply(token: 'click-1')

      expect(support_case.events.count).to eq(1)
      expect(sent_to_customer.size).to eq(1)
      expect(client).to have_received(:chat).once
    end

    it 'never sends the raw text of the team when the AI does not answer' do
      allow(client).to receive(:chat).and_return(Crm::Ai::Result.blocked(:provider_missing, usage: nil))
      reply
      deliver

      expect(sent_to_customer).to be_empty
      expect(support_case).to have_attributes(status: 'open', attention: 'not_sent', waiting_on: nil)
      expect(last_event).to have_attributes(delivery_status: 'not_sent', delivery_reason: 'ai_unavailable')
      expect(notes.last).to include('Nota fiscal')
    end
  end

  describe 'when the customer cannot be told' do
    it 'refuses up front, saving nothing, when a person has the conversation' do
      conversation.update!(assignee: person)

      expect { reply }.to raise_error(Crm::SupportCases::Reply::Refused) { |error| expect(error.code).to eq('human_took_over') }
      expect(support_case.events).to be_empty
    end

    it 'drops the message when a person replies while it waits, and the case says why' do
      reply
      perform_enqueued_jobs(only: Crm::SupportCases::ReplyJob)
      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, sender: person, content: 'Oi, sou a Ana')
      deliver

      expect(sent_to_customer).to eq(['Oi, sou a Ana'])
      expect(support_case).to have_attributes(status: 'open', attention: 'not_sent')
      expect(last_event.delivery_reason).to eq('human_took_over')
    end

    it 'checks again while the AI writes: a person who came in the meantime wins' do
      allow(client).to receive(:chat) do
        Conversation.find(conversation.id).update!(assignee: person)
        answer
      end
      reply
      deliver

      expect(sent_to_customer).to be_empty
      expect(last_event.delivery_reason).to eq('human_took_over')
    end

    it 'warns the team when the WhatsApp 24 hour window is over' do
      allow_any_instance_of(Conversation).to receive(:can_reply?).and_return(true) # rubocop:disable RSpec/AnyInstance
      reply
      perform_enqueued_jobs(only: Crm::SupportCases::ReplyJob)
      allow_any_instance_of(Conversation).to receive(:can_reply?).and_return(false) # rubocop:disable RSpec/AnyInstance
      deliver

      expect(sent_to_customer).to be_empty
      expect(support_case).to have_attributes(status: 'open', attention: 'not_sent')
      expect(last_event.delivery_reason).to eq('messaging_window_closed')
      expect(described_class.delivery_block(conversation)).to eq('messaging_window_closed')
    end

    it 'goes back to the team when the AI was turned off in the inbox' do
      agent.crm_ai_agent_inboxes.destroy_all
      expect(described_class.delivery_block(conversation)).to eq('ai_turned_off')
    end

    it 'still answers a conversation that was resolved or snoozed' do
      conversation.resolved!
      reply
      deliver
      expect(sent_to_customer.size).to eq(1)
    end

    it 'opens the case again when the channel refuses the message afterwards' do
      reply
      deliver
      conversation.messages.outgoing.last.update!(status: :failed)

      expect(support_case.reload).to have_attributes(status: 'open', attention: 'not_sent', resolved_at: nil)
      expect(last_event.delivery_reason).to eq('channel_rejected')
    end

    it 'says when only part of the message arrived, and does not offer to repeat it' do
      long_text = "#{'Primeira parte. ' * 4}\n\n#{'Segunda parte. ' * 4}"
      CrmSendGuard.create!(account: account, inbox: inbox, enabled: false, max_bubble_chars: 80)
      allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: long_text, usage: nil))
      reply
      deliver
      expect(last_event.outbound_rows.count).to be > 1
      conversation.messages.outgoing.where(private: false).last.update!(status: :failed)

      expect(last_event).to have_attributes(delivery_status: 'partial', delivery_reason: 'channel_rejected')
      expect(support_case.reload.attention).to eq('not_sent')
      expect(Crm::SupportCases::Retry.retryable(support_case)).to be_nil
    end
  end

  describe 'trying again' do
    def retry_reply
      Crm::SupportCases::Retry.new(support_case: support_case.reload, user: person).perform
    end

    before do
      allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('timeout', usage: nil), answer)
      reply
      deliver
    end

    it 'sends the same answer once, even on a double click, and keeps the failed try' do
      retry_reply
      retry_reply
      deliver

      expect(sent_to_customer).to eq(['Sua segunda via foi emitida.'])
      expect(support_case.events.pluck(:delivery_status)).to eq(%w[not_sent sent])
      expect(support_case.status).to eq('resolved')
    end

    it 'does not repeat a refused message that someone sent again from the conversation' do
      retry_reply
      deliver
      message = conversation.messages.outgoing.where(private: false).last
      message.update!(status: :failed)
      message.update!(status: :sent)
      retry_reply
      deliver

      expect(sent_to_customer.size).to eq(1)
      expect(support_case).to have_attributes(status: 'resolved', attention: nil)
    end

    it 'is refused while a person has the conversation' do
      conversation.update!(assignee: person)
      expect { retry_reply }.to raise_error(Crm::SupportCases::Reply::Refused)
    end

    it 'recovers an answer whose worker died, but not one still being written' do
      retry_reply
      clear_enqueued_jobs
      expect(Crm::SupportCases::Retry.retryable(support_case.reload)).to be_nil

      travel(11.minutes) do
        retry_reply
        deliver
      end
      expect(sent_to_customer.size).to eq(1)
      expect(support_case.status).to eq('resolved')
    end
  end

  describe 'ask_customer' do
    it 'asks, waits for the customer and comes back to the team with the answer' do
      reply('ask_customer', 'Qual é o CNPJ?')
      deliver
      expect(support_case).to have_attributes(status: 'acknowledged', waiting_on: 'customer', resolved_at: nil)

      actions = Crm::AiAgents::Actions.new(agent: agent, conversation: conversation)
      expect(actions.tool_names).to include('provide_case_answer')
      expect(actions.prompt_section).to include("Case id #{support_case.id}")
      actions.apply([{ id: 'c', name: 'provide_case_answer', arguments: { 'case_id' => support_case.id, 'answer' => '11.222.333/0001-44' } }])

      expect(support_case.reload).to have_attributes(status: 'open', waiting_on: nil, attention: 'customer_answered')
      expect(last_event).to have_attributes(kind: 'customer_answered', content: '11.222.333/0001-44')
      expect(Crm::AiAgents::Actions.new(agent: agent, conversation: conversation).tool_names).not_to include('provide_case_answer')
      expect { reply }.not_to raise_error
    end

    it 'lets the team stop waiting, and only then close it as done' do
      reply('ask_customer', 'Qual é o CNPJ?')
      deliver
      expect { reply }.to raise_error(Crm::SupportCases::Reply::Refused)
      described_class.stop_waiting!(support_case, person)

      expect(support_case.reload).to have_attributes(waiting_on: nil, status: 'acknowledged')
      expect(last_event.kind).to eq('stopped_waiting')
    end
  end

  describe 'escalate' do
    it 'closes the case, pauses the AI and tells the customer a person comes' do
      reply('escalate', 'Precisa de aprovação do gerente')
      handoff = CrmAiHandoff.find_by!(conversation: conversation)
      expect(handoff).to have_attributes(reason: 'case_escalated', status: 'open')
      expect(handoff.summary).to include('Precisa de aprovação')
      expect(handoff.pending_question).to eq('Nota fiscal')

      conversation.update!(assignee: person)
      deliver
      expect(sent_to_customer).to eq(['Vou chamar uma pessoa.'])
      expect(support_case).to have_attributes(status: 'resolved', outcome: 'escalate')
      expect(client).not_to have_received(:chat)
    end

    it 'does not write to who the AI suspects is spam or another robot' do
      create(:crm_ai_handoff, account: account, conversation: conversation, reason: 'possible_spam')

      reply('escalate', 'Precisa de aprovação do gerente')
      deliver
      expect(sent_to_customer).to be_empty
    end
  end

  it 'closes without telling the customer' do
    reply('close', 'Duplicado')
    deliver
    expect(sent_to_customer).to be_empty
    expect(support_case).to have_attributes(status: 'resolved', outcome: 'close', resolution: 'Duplicado')
  end

  it 'refuses pilot and closed cases, unknown decisions and empty answers' do
    pilot = SupportCase.create!(conversation: conversation, source_message: conversation.messages.first, title: 'Piloto', details: 'Teste')
    expect { reply(target: pilot) }.to raise_error(Crm::SupportCases::Reply::Refused) { |error| expect(error.code).to eq('pilot') }
    expect { reply('other') }.to raise_error(Crm::SupportCases::Reply::Refused)
    expect { reply('done', ' ') }.to raise_error(Crm::SupportCases::Reply::Refused)
    reply('close', 'Duplicado')
    expect { reply }.to raise_error(Crm::SupportCases::Reply::Refused) { |error| expect(error.code).to eq('resolved') }
  end

  it 'has a text in both languages for every reason and refusal' do
    refusals = %w[outcome_invalid content_blank content_long resolved pilot waiting_delivery waiting_customer]
    keys = described_class::REASONS.map { |code| "reasons.#{code}" } + refusals.map { |code| "refused.#{code}" }
    missing = %i[en pt_BR].product(keys).reject { |locale, key| I18n.exists?("crm_support_cases.#{key}", locale) }
    expect(missing).to be_empty
  end

  describe '.customer_added!' do
    it 'writes the new request in the case and puts it back in Novos' do
      support_case.acknowledge!(person)

      expect(described_class.customer_added!(support_case, 'Quero também a nota de março')).to be(true)
      expect(support_case.reload).to have_attributes(attention: SupportCase::CUSTOMER_ADDED, status: 'open')
      expect(support_case.events.last).to have_attributes(kind: 'customer_added', content: 'Quero também a nota de março')
    end

    it 'keeps an attention that is already there' do
      support_case.update!(attention: SupportCase::NOT_SENT)

      described_class.customer_added!(support_case, 'Mais uma coisa')
      expect(support_case.reload.attention).to eq(SupportCase::NOT_SENT)
    end

    it 'takes nothing when the case is closed, the answer is on its way or the case is full' do
      support_case.update!(waiting_on: SupportCase::WAITING_DELIVERY)
      expect(described_class.customer_added!(support_case, 'Oi')).to be(false)

      support_case.update!(waiting_on: nil)
      stub_const("#{described_class}::MAX_CUSTOMER_ADDED", 1)
      described_class.customer_added!(support_case, 'Primeiro')
      expect(described_class.customer_added!(support_case, 'Segundo')).to be(false)

      support_case.resolve!(resolution: 'Feito', user: person)
      expect(described_class.customer_added!(support_case, 'Depois')).to be(false)
      expect(support_case.events.where(kind: 'customer_added').pluck(:content)).to eq(['Primeiro'])
    end
  end

  describe '.reminder_settings' do
    it 'is on, every 24 hours, 3 times, unless the account says otherwise' do
      expect(described_class.reminder_settings(account)).to eq(enabled: true, interval_hours: 24, max: 3)

      account.update!(settings: account.settings.merge('case_reminder_enabled' => false, 'case_reminder_interval_hours' => 4,
                                                       'case_reminder_max' => 5))
      expect(described_class.reminder_settings(account)).to eq(enabled: false, interval_hours: 4, max: 5)
    end

    it 'refuses values out of range' do
      account.settings = account.settings.merge('case_reminder_interval_hours' => 0, 'case_reminder_max' => 11)

      expect(account).not_to be_valid
      expect(described_class.reminder_settings(account)).to include(interval_hours: 24, max: 3)
    end
  end
end
