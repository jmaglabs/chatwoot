require 'rails_helper'

RSpec.describe CrmAiAgentListener do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:human) { create(:user, account: account, role: :agent) }
  let!(:agent) do
    create(:crm_ai_agent, account: account).tap { |item| item.crm_ai_agent_inboxes.create!(inbox: inbox) }
  end
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }

  def message(**attrs)
    create(:message, account: account, inbox: inbox, conversation: conversation, **attrs)
  end

  it 'schedules an answer about 5 seconds after a public customer message' do
    freeze_time do
      expect { message(message_type: :incoming, sender: conversation.contact, content: 'Oi') }
        .to have_enqueued_job(Crm::AiAgents::MessageJob).at(5.seconds.from_now)
    end
  end

  it 'ignores private notes, empty messages and inboxes without an AI agent' do
    expect { message(message_type: :outgoing, sender: human, content: 'nota', private: true) }.not_to have_enqueued_job(Crm::AiAgents::MessageJob)
    agent.crm_ai_agent_inboxes.destroy_all
    expect { message(message_type: :incoming, sender: conversation.contact, content: 'Oi') }.not_to have_enqueued_job(Crm::AiAgents::MessageJob)
  end

  it 'schedules an answer for a message without text only when an agent reads files' do
    expect { message(message_type: :incoming, sender: conversation.contact, content: nil) }.not_to have_enqueued_job(Crm::AiAgents::MessageJob)
    %i[hear_audio see_images read_pdfs].each do |option|
      agent.update!(hear_audio: option == :hear_audio, see_images: option == :see_images, read_pdfs: option == :read_pdfs)
      expect { message(message_type: :incoming, sender: conversation.contact, content: nil) }.to have_enqueued_job(Crm::AiAgents::MessageJob)
    end
  end

  it 'pauses the AI when a person replies in public, and gives it back when the conversation is resolved' do
    message(message_type: :outgoing, sender: human, content: 'Oi, sou a Ana')

    handoff = CrmAiHandoff.find_by!(conversation: conversation)
    expect(handoff).to have_attributes(reason: 'manual', status: 'acknowledged', acknowledged_by: human)

    message(message_type: :outgoing, sender: human, content: 'Mais algo?')
    expect(CrmAiHandoff.where(conversation: conversation).count).to eq(1)

    conversation.resolved!
    expect(handoff.reload.status).to eq('released')
  end

  it 'pauses the agent the conversation was passed to and starts again with triage after resolving' do
    finance = create(:crm_ai_agent, account: account)
    agent.update!(role: 'triage')
    agent.routes.create!(target_agent: finance)
    CrmAiConversationAgent.assign!(conversation, finance, from: agent)

    message(message_type: :outgoing, sender: human, content: 'Oi, sou a Ana')
    expect(CrmAiHandoff.find_by!(conversation: conversation).crm_ai_agent).to eq(finance)

    conversation.resolved!
    expect(CrmAiConversationAgent.where(conversation: conversation)).to be_empty
    expect(CrmAiAgent.for_conversation(conversation)).to eq(agent)
  end

  it 'attends the open alert of a handoff when a person replies in public' do
    handoff = create(:crm_ai_handoff, account: account, conversation: conversation, crm_ai_agent: agent)

    message(message_type: :outgoing, sender: human, content: 'nota', private: true)
    message(message_type: :outgoing, sender: agent.agent_bot, content: 'Já chamo alguém')
    expect(handoff.reload.status).to eq('open')

    message(message_type: :outgoing, sender: human, content: 'Oi, sou a Ana')
    expect(handoff.reload).to have_attributes(status: 'acknowledged', acknowledged_by: human)
    expect(CrmAiHandoff.where(conversation: conversation).count).to eq(1)
  end

  it 'attends the alert even when the agent left the inbox' do
    handoff = create(:crm_ai_handoff, account: account, conversation: conversation, crm_ai_agent: agent)
    agent.crm_ai_agent_inboxes.destroy_all

    message(message_type: :outgoing, sender: human, content: 'Oi')
    expect(handoff.reload).to have_attributes(status: 'acknowledged', acknowledged_by: human)
  end

  it 'does not treat AI agent bot messages as a takeover' do
    message(message_type: :outgoing, sender: agent.agent_bot, content: 'Olá!')

    expect(CrmAiHandoff.count).to eq(0)
  end

  describe 'what a macro that waits for silence sends' do
    let(:run) { MacroRun.start(macro: create(:macro, account: account), conversation: conversation, user: human) }

    def macro_message(**attrs)
      message(message_type: :outgoing, sender: human, content: 'Estamos encerrando', content_attributes: { macro_run_id: run.id }, **attrs)
    end

    it 'does not take over from the AI, which answers neither it nor starts a follow-up, but does answer the customer' do
      expect { macro_message }.not_to have_enqueued_job(Crm::AiAgents::MessageJob)
      expect(enqueued_jobs.pluck('job_class')).not_to include(a_string_matching(/Followup/))
      expect(CrmAiHandoff.where(conversation: conversation)).to be_empty

      answer = nil
      expect { answer = message(message_type: :incoming, sender: conversation.contact, content: 'Espera!') }
        .to have_enqueued_job(Crm::AiAgents::MessageJob)
      expect(Crm::AiAgents::TurnGuard.new(answer, conversation.reload).agent).to eq(agent)
    end

    it 'attends an open handoff, as before' do
      handoff = create(:crm_ai_handoff, account: account, conversation: conversation, crm_ai_agent: agent)

      macro_message

      expect(handoff.reload).to have_attributes(status: 'acknowledged', acknowledged_by: human)
      expect(CrmAiHandoff.where(conversation: conversation).count).to eq(1)
    end

    it 'keeps the AI out of a conversation a person has' do
      conversation.update!(assignee: human)

      macro_message

      expect(CrmAiHandoff.find_by!(conversation: conversation)).to have_attributes(reason: 'manual', status: 'acknowledged')
    end

    it 'takes the mark of another conversation for nothing' do
      other = MacroRun.start(macro: run.macro, conversation: create(:conversation, account: account, inbox: inbox), user: human)

      message(message_type: :outgoing, sender: human, content: 'Oi', content_attributes: { macro_run_id: other.id })

      expect(CrmAiHandoff.paused_for?(conversation)).to be(true)
    end
  end
end
