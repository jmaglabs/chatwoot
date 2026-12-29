require 'rails_helper'

# Resolving a conversation a person took from the AI gives it back to the AI
# (CrmAiAgentListener#conversation_resolved and Message#reopen_resolved_conversation).
RSpec.describe Crm::AiAgents::BackOnResolve do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:ana) { create(:user, account: account, role: :agent, name: '[TESTE] Ana') }
  let!(:ai) { create(:crm_ai_agent, account: account).tap { |item| item.crm_ai_agent_inboxes.create!(inbox: inbox) } }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: create(:contact, account: account), status: :pending) }
  let(:given_back) { I18n.t('crm_ai_agents.activity.given_back_on_resolve') }

  def message(**attrs)
    create(:message, account: account, inbox: inbox, conversation: conversation, content: '[TESTE] Oi', **attrs)
  end

  def customer_writes
    message(message_type: :incoming, sender: conversation.contact)
  end

  def activities
    conversation.messages.activity.pluck(:content)
  end

  # A person answered the customer: the conversation is open and the AI is paused.
  def person_takes_it
    message(message_type: :outgoing, sender: ana)
    expect(conversation.reload.status).to eq('open')
    expect(CrmAiHandoff.paused_for?(conversation)).to be(true)
  end

  # "Assumir" in the Atendimento: assigned to the person, and the AI paused.
  def person_assumes_it
    Crm::AttendanceHandover.new(conversation: Conversation.find(conversation.id), user: ana).take!
    expect(conversation.reload).to have_attributes(status: 'open', assignee: ana)
    expect(CrmAiHandoff.paused_for?(conversation)).to be(true)
  end

  before { create(:inbox_member, inbox: inbox, user: ana) }

  it 'gives the conversation back to the AI on resolve, and the AI answers the next customer message' do
    person_assumes_it

    perform_enqueued_jobs(only: Conversations::ActivityMessageJob) { conversation.update!(status: :resolved) }

    expect(CrmAiHandoff.paused_for?(conversation)).to be(false)
    expect(activities).to include(given_back)
    # Who resolved it stays for the reports until the customer writes again.
    expect(conversation.reload.assignee).to eq(ana)

    answer = nil
    expect { answer = customer_writes }.to have_enqueued_job(Crm::AiAgents::MessageJob)
    expect(conversation.reload).to have_attributes(status: 'pending', assignee: nil)
    expect(Crm::AiAgents::TurnGuard.new(answer, conversation).agent).to eq(ai)
  end

  it 'gives back a conversation a person only answered' do
    person_takes_it

    perform_enqueued_jobs(only: Conversations::ActivityMessageJob) { conversation.update!(status: :resolved) }

    expect(CrmAiHandoff.paused_for?(conversation)).to be(false)
    expect(activities).to include(given_back)
    expect { customer_writes }.to have_enqueued_job(Crm::AiAgents::MessageJob)
    expect(conversation.reload).to have_attributes(status: 'pending', assignee: nil)
  end

  it 'gives it back when a macro resolves it' do
    person_assumes_it
    macro = create(:macro, account: account, actions: [{ 'action_name' => 'resolve_conversation', 'action_params' => nil }])

    perform_enqueued_jobs(only: Conversations::ActivityMessageJob) { Macros::ExecutionService.new(macro, conversation, ana).perform }

    expect(conversation.reload.status).to eq('resolved')
    expect(activities).to include(given_back)
    customer_writes
    expect(conversation.reload).to have_attributes(status: 'pending', assignee: nil)
  end

  it 'gives it back when the bulk action resolves it' do
    person_takes_it

    perform_enqueued_jobs(only: Conversations::ActivityMessageJob) do
      BulkActionsJob.perform_now(account: account, user: ana,
                                 params: { type: 'Conversation', fields: { status: 'resolved' }, ids: [conversation.display_id] })
    end

    expect(conversation.reload.status).to eq('resolved')
    expect(activities).to include(given_back)
    expect(CrmAiHandoff.paused_for?(conversation)).to be(false)
  end

  it 'gives back a conversation only assigned to a person, without a pause' do
    conversation.update!(status: :open, assignee: ana)

    perform_enqueued_jobs(only: Conversations::ActivityMessageJob) { conversation.update!(status: :resolved) }

    expect(activities).to include(given_back)
    customer_writes
    expect(conversation.reload).to have_attributes(status: 'pending', assignee: nil)
  end

  it 'records nothing when the AI already had it' do
    perform_enqueued_jobs(only: Conversations::ActivityMessageJob) { conversation.update!(status: :resolved) }

    expect(activities).not_to include(given_back)
  end

  it 'does not give back a contact with the AI blocked' do
    person_assumes_it
    create(:crm_contact_ai_block, contact: conversation.contact)

    perform_enqueued_jobs(only: Conversations::ActivityMessageJob) { conversation.update!(status: :resolved) }

    expect(activities).not_to include(given_back)
    expect { customer_writes }.not_to have_enqueued_job(Crm::AiAgents::MessageJob)
    expect(conversation.reload).to have_attributes(status: 'open', assignee: ana)
  end

  it 'keeps the pause while the customer asked for a person and nobody attended it' do
    create(:crm_ai_handoff, account: account, conversation: conversation, crm_ai_agent: ai, reason: 'customer_asked', status: 'open')

    perform_enqueued_jobs(only: Conversations::ActivityMessageJob) { conversation.update!(status: :resolved) }

    expect(CrmAiHandoff.paused_for?(conversation)).to be(true)
    expect(activities).not_to include(given_back)
    customer_writes
    expect(conversation.reload.status).to eq('pending')
  end

  it 'gives back once a person attended the request of the customer' do
    handoff = create(:crm_ai_handoff, account: account, conversation: conversation, crm_ai_agent: ai, reason: 'customer_asked', status: 'open')
    person_takes_it
    expect(handoff.reload.status).to eq('acknowledged')

    perform_enqueued_jobs(only: Conversations::ActivityMessageJob) { conversation.update!(status: :resolved) }

    expect(handoff.reload.status).to eq('released')
    expect(activities).to include(given_back)
  end

  it 'changes nothing in an inbox without an AI agent' do
    ai.crm_ai_agent_inboxes.destroy_all
    conversation.update!(status: :open, assignee: ana)

    perform_enqueued_jobs(only: Conversations::ActivityMessageJob) { conversation.update!(status: :resolved) }

    expect(activities).not_to include(given_back)
    customer_writes
    expect(conversation.reload).to have_attributes(status: 'open', assignee: ana)
  end

  it 'writes the activity in the language of the account' do
    account.update!(locale: 'pt_BR')
    person_takes_it

    perform_enqueued_jobs(only: Conversations::ActivityMessageJob) { conversation.update!(status: :resolved) }

    expect(activities).to include('Devolvida para a IA ao resolver')
  end
end
