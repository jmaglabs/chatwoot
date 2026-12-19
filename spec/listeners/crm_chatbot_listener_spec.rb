require 'rails_helper'

RSpec.describe CrmChatbotListener do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:flow) { { 'triggers' => [{ 'type' => 'any_message' }], 'start' => 'b1', 'blocks' => [{ 'id' => 'b1', 'type' => 'ai' }] } }
  let!(:chatbot) { create(:crm_chatbot, account: account, inbox: inbox, flow: flow) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }

  def message(**attrs)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'Oi', **attrs)
  end

  it 'waits 2 seconds for the rest of a burst' do
    freeze_time do
      expect { message }.to have_enqueued_job(Crm::Chatbots::MessageJob).at(2.seconds.from_now)
    end
  end

  it 'answers before the AI agents, which only get what the chatbot passes to them' do
    create(:crm_ai_agent, account: account).crm_ai_agent_inboxes.create!(inbox: inbox)

    expect { message }.not_to have_enqueued_job(Crm::AiAgents::MessageJob)
    CrmChatbotRun.create!(account: account, chatbot: chatbot, conversation: conversation, status: :to_ai, ai_in_charge: true)
    expect { message }.to have_enqueued_job(Crm::AiAgents::MessageJob)
    expect { message }.not_to have_enqueued_job(Crm::Chatbots::MessageJob)
  end

  it 'leaves alone private notes, conversations with people and inboxes without a live chatbot' do
    expect { message(private: true) }.not_to have_enqueued_job(Crm::Chatbots::MessageJob)

    conversation.open!
    expect { message }.not_to have_enqueued_job(Crm::Chatbots::MessageJob)

    chatbot.update!(enabled: false)
    expect { message(conversation: create(:conversation, account: account, inbox: inbox, status: :pending)) }
      .not_to have_enqueued_job(Crm::Chatbots::MessageJob)
  end

  it 'never answers with the module off' do
    account.disable_features!('chatbots')
    expect { message }.not_to have_enqueued_job(Crm::Chatbots::MessageJob)
    expect(conversation).to be_open
  end
end
