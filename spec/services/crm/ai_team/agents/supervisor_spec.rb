require 'rails_helper'

# Test times are set straight in the database.
# rubocop:disable Rails/SkipsModelValidations

# Everything is counted in the test database: no AI call, no message sent.
RSpec.describe Crm::AiTeam::Agents::Supervisor do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator, name: '[TESTE] Admin') }
  let(:agent) { create(:user, account: account, role: :agent, name: '[TESTE] Bia') }
  let(:inbox) { create(:inbox, account: account, name: '[TESTE] Site') }

  def conversation(waiting:, status: :open, assignee: nil, name: '[TESTE] Cliente')
    contact = create(:contact, account: account, name: name)
    create(:conversation, account: account, inbox: inbox, contact: contact, status: status, assignee: assignee).tap do |record|
      record.update_columns(waiting_since: waiting&.ago)
    end
  end

  def answer(user = admin, question = 'Quem está esperando na fila agora?')
    described_class.new(account: account, user: user).answer(question, history: [])
  end

  it 'sums up the queue, the late ones, the AI failures and the follow-ups, with links' do
    oldest = conversation(waiting: 30.hours, name: '[TESTE] Ana')
    newer = conversation(waiting: 5.hours)
    conversation(waiting: 6.hours, assignee: agent)
    resolved = conversation(waiting: 50.hours, status: :resolved)
    create(:crm_ai_handoff, account: account, conversation: resolved, reason: 'tool_failed', status: 'released')
    create(:crm_ai_handoff, account: account, conversation: resolved, reason: 'requested_by_ai', status: 'released')
    create(:crm_ai_handoff, account: account, conversation: resolved, reason: 'ai_unavailable', status: 'released',
                            created_at: 2.days.ago)
    create(:crm_ai_usage, account: account, status: 'error')
    flow = create(:crm_followup_flow, account: account)
    create(:crm_followup_run, flow: flow, conversation: newer, status: :waiting, wake_at: 1.hour.ago)
    create(:crm_followup_run, flow: create(:crm_followup_flow, account: account), conversation: newer, status: :waiting,
                              wake_at: 5.minutes.ago)
    create(:crm_followup_run, flow: flow, conversation: oldest, status: :failed)

    reply = answer

    expect(reply.payload[:numbers]).to include(
      queue: 2, guidance: 0, handoffs: 0, cases: 0, late: 3, very_late: 1, late_people: [{ name: '[TESTE] Bia', count: 1 }],
      ai_handoffs: { 'tool_failed' => 1 }, ai_errors: 1, followups_late: 1, followups_failed: 1
    )
    expect(reply.content).to include(I18n.t('crm_ai_team.supervisor.queue', count: 2))
      .and include("##{oldest.display_id}")
      .and include(I18n.t('crm_ai_team.supervisor.next_step.very_late'))
    expect(reply.actions.pluck(:type)).to eq(%w[link list link link schedule])
    expect(reply.actions.values_at(0, 2, 3)).to match([include(route: 'crm_attendance', query: { tab: 'queue' }),
                                                       include(route: 'crm_attendance', query: { tab: 'late', late: 4 }),
                                                       include(route: 'crm_followups')])
    expect(reply.actions.second[:items].first).to include(name: "##{oldest.display_id} · [TESTE] Ana", route: 'inbox_conversation',
                                                          params: { conversation_id: oldest.display_id })
    expect(reply.actions.second[:items].first[:detail]).to eq("[TESTE] Site · #{I18n.t('crm_ai_team.waited.hours', count: 30)}")
  end

  it 'leaves the emails of the Webmail out' do
    email_inbox = create(:channel_email, account: account).inbox
    email = create(:conversation, account: account, inbox: email_inbox)
    email.update_columns(waiting_since: 30.hours.ago)
    create(:crm_ai_handoff, account: account, conversation: email, reason: 'tool_failed')
    create(:crm_ai_usage, account: account, conversation: email, status: 'error')
    create(:crm_ai_usage, account: account, status: 'error')

    # The AI error of no conversation stays.
    expect(answer.payload[:numbers]).to include(queue: 0, guidance: 0, late: 0, very_late: 0, ai_handoffs: {}, ai_errors: 1)
  end

  it 'tells what the AI asks the team apart from the queue' do
    create(:crm_ai_handoff, account: account, conversation: conversation(waiting: 2.hours), reason: 'requested_by_ai')
    conversation(waiting: 1.hour)

    reply = answer

    expect(reply.payload[:numbers]).to include(queue: 1, guidance: 1, handoffs: 1, cases: 0)
    expect(reply.content).to include(I18n.t('crm_ai_team.supervisor.guidance', count: 1, handoffs: 1, cases: 0))
      .and include(I18n.t('crm_ai_team.supervisor.next_step.guidance'))
    expect(reply.actions.pluck(:query).compact).to eq([{ tab: 'queue' }, { tab: 'guidance' }])
    expect(reply.actions.third[:items].size).to eq(2)
  end

  it 'says all is well when nobody waits' do
    reply = answer

    expect(reply.content).to include(I18n.t('crm_ai_team.supervisor.queue_empty'))
      .and include(I18n.t('crm_ai_team.supervisor.ai_ok'))
      .and include(I18n.t('crm_ai_team.supervisor.next_step.all_good'))
    expect(reply.actions.pluck(:type)).to eq(%w[link schedule])
  end

  it 'counts only the conversations the person may see' do
    conversation(waiting: 30.hours)
    create(:crm_ai_usage, account: account, status: 'error')

    reply = answer(agent)

    expect(reply.payload[:numbers]).to include(queue: 0, late: 0, ai_errors: 0)

    create(:inbox_member, user: agent, inbox: inbox)
    expect(answer(agent).payload[:numbers]).to include(queue: 1, late: 1)
  end

  it 'changes nothing' do
    waiting = conversation(waiting: 30.hours)

    expect { answer }.not_to(change { [waiting.reload.attributes, Message.count, CrmAiHandoff.count] })
  end
end
# rubocop:enable Rails/SkipsModelValidations
