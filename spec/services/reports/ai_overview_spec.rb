require 'rails_helper'

RSpec.describe Reports::AiOverview do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:luna) { create(:crm_ai_agent, account: account, name: 'Luna') }
  let(:sol) { create(:crm_ai_agent, account: account, name: 'Sol') }

  def overview(**)
    described_class.new(account: account, time_zone: 'America/Sao_Paulo', **).perform
  end

  def conversation
    create(:conversation, account: account, inbox: inbox)
  end

  # One AI answer to one customer message, sent `at`.
  def answer(conv, agent: luna, at: 1.day.ago, status: :sent, source_type: 'ai_agent')
    customer = create(:message, account: account, inbox: inbox, conversation: conv, message_type: :incoming)
    create(:crm_outbound_message, conversation: conv, source_type: source_type, source_id: customer.id, status: status,
                                  sent_at: at, sender: agent.agent_bot)
  end

  it 'counts the conversations and messages the AI answered, and the ones it solved alone' do
    solved = conversation
    2.times { answer(solved) }
    handed = conversation
    answer(handed)
    create(:crm_ai_handoff, account: account, conversation: handed, crm_ai_agent_id: luna.id, reason: 'customer_asked')
    human = conversation
    answer(human)
    create(:message, account: account, inbox: inbox, conversation: human, message_type: :outgoing,
                     sender: create(:user, account: account))
    answer(conversation)
    answer(conversation, at: 40.days.ago)
    answer(conversation, status: :failed)
    answer(conversation, source_type: 'ai_handoff')
    create(:crm_outbound_message, conversation: create(:conversation), source_type: 'ai_agent', status: :sent, sent_at: 1.day.ago)
    # Resolved after the messages: a customer message reopens a resolved conversation.
    [solved, handed, human].each { |conv| conv.update!(status: :resolved) }

    totals = overview[:totals]

    expect(totals).to include(conversations: 4, replies: 5, resolved_without_human: 1, resolved_rate: 25.0, handoff_rate: 25.0)
  end

  it 'keeps the handoff rate to the conversations the AI answered, never above 100%' do
    answered = conversation
    answer(answered)
    create(:crm_ai_handoff, account: account, conversation: answered, crm_ai_agent_id: luna.id, reason: 'reply_limit')
    answer(conversation)
    create(:crm_ai_handoff, account: account, conversation: conversation, crm_ai_agent_id: luna.id, reason: 'ai_unavailable')
    create(:crm_ai_handoff, account: account, conversation: conversation, crm_ai_agent_id: luna.id, reason: 'customer_asked')
    create(:crm_ai_handoff, account: account, conversation: conversation, reason: 'manual')

    result = overview

    expect(result[:totals]).to include(conversations: 2, handoff_rate: 50.0)
    expect(result[:handoffs][:total]).to eq(4)
  end

  it 'shows how the handoffs went: by reason, attended, wait and still open' do
    conv = conversation
    answer(conv)
    create(:crm_ai_handoff, account: account, conversation: conv, crm_ai_agent_id: luna.id, reason: 'customer_asked',
                            status: 'acknowledged', created_at: 2.hours.ago, acknowledged_at: 1.hour.ago)
    create(:crm_ai_handoff, account: account, conversation: conversation, crm_ai_agent_id: luna.id, reason: 'reply_limit')
    create(:crm_ai_handoff, account: account, conversation: conversation, reason: 'manual', created_at: 60.days.ago)
    create(:crm_ai_handoff)
    create(:crm_ai_handoff, account: account, conversation: conversation, reason: 'chatbot')

    handoffs = overview[:handoffs]

    expect(handoffs).to include(total: 2, attended: 1, open_now: 2)
    expect(handoffs[:avg_time_to_attend]).to be_within(5).of(3600)
    expect(handoffs[:by_reason]).to eq('requested_by_ai' => 0, 'customer_asked' => 1, 'ai_unavailable' => 0,
                                       'reply_limit' => 1, 'manual' => 0, 'followup' => 0, 'case_escalated' => 0,
                                       'audio_unread' => 0, 'photo_unread' => 0, 'pdf_unread' => 0, 'video_unread' => 0,
                                       'tool_failed' => 0, 'possible_spam' => 0, 'possible_bot' => 0)
  end

  it 'lists the actions and each agent with activity, leaving idle agents out' do
    conv = conversation
    answer(conv, agent: luna)
    answer(conversation, agent: sol)
    answer(conversation, agent: sol)
    create(:crm_ai_agent, account: account, name: 'Parado')
    CrmAiActionEvent.record(agent: luna, conversation: conv, action: 'move_card')
    CrmAiActionEvent.record(agent: luna, conversation: conv, action: 'open_case')
    travel_to(40.days.ago) { CrmAiActionEvent.record(agent: luna, conversation: conv, action: 'open_case') }

    result = overview

    expect(result[:agents_count]).to eq(3)
    expect(result[:actions]).to eq('move_card' => 1, 'open_case' => 1, 'start_followup' => 0, 'cancel_followup' => 0,
                                   'create_reminder' => 0, 'add_label' => 0)
    expect(result[:agents].map { |row| row.slice(:name, :conversations, :replies, :actions) })
      .to eq([{ name: 'Sol', conversations: 2, replies: 2, actions: 0 }, { name: 'Luna', conversations: 1, replies: 1, actions: 2 }])
  end

  it 'fills every day of the period in the account time zone' do
    answer(conversation, at: Time.zone.now.beginning_of_hour)

    daily = overview(days: 7)[:daily]

    expect(daily.size).to eq(7)
    expect(daily.last[:date]).to eq(ActiveSupport::TimeZone['America/Sao_Paulo'].today.iso8601)
    expect(daily.sum { |day| day[:replies] }).to eq(1)
  end
end
