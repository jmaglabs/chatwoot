require 'rails_helper'

RSpec.describe Inboxes::ReleaseBotConversationsJob do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account, enable_auto_assignment: false) }
  let(:agent) { create(:crm_ai_agent, account: account) }
  let!(:link) { agent.crm_ai_agent_inboxes.create!(inbox: inbox) }
  let!(:conversation) { create(:conversation, account: account, inbox: inbox) }

  it 'is scheduled when the last agent or bot leaves the inbox' do
    second = create(:crm_ai_agent, account: account).crm_ai_agent_inboxes.create!(inbox: inbox)
    expect { second.destroy! }.not_to have_enqueued_job(described_class)
    expect { link.destroy! }.to have_enqueued_job(described_class).with(inbox.id).at(a_value_within(5.seconds).of(5.minutes.from_now))

    bot_link = create(:agent_bot_inbox, inbox: inbox, agent_bot: create(:agent_bot, account: account))
    expect { bot_link.destroy! }.to have_enqueued_job(described_class).with(inbox.id)

    hook = create(:integrations_hook, :dialogflow, account: account, inbox: inbox)
    expect { hook.destroy! }.to have_enqueued_job(described_class).with(inbox.id)
  end

  it 'leaves the conversations alone while something still answers' do
    described_class.perform_now(inbox.id)

    expect(conversation.reload.status).to eq('pending')
  end

  it 'opens the waiting conversations once nothing answers, without alerting about each one' do
    link.destroy!
    conversation.update!(waiting_since: nil)
    allow(Rails.configuration.dispatcher).to receive(:dispatch).and_call_original

    described_class.perform_now(inbox.id)

    expect(conversation.reload.status).to eq('open')
    expect(conversation.waiting_since).to be_present
    expect(Rails.configuration.dispatcher).not_to have_received(:dispatch).with('conversation.bot_handoff', any_args)
  end

  it 'does not touch what the team put in pending, snoozed or resolved' do
    person = create(:user, account: account, role: :agent)
    create(:inbox_member, inbox: inbox, user: person)
    taken = create(:conversation, account: account, inbox: inbox, assignee: person)
    closed = create(:conversation, account: account, inbox: inbox).tap(&:resolved!)
    link.destroy!

    described_class.perform_now(inbox.id)

    expect(taken.reload).to have_attributes(status: 'pending', assignee_id: person.id)
    expect(closed.reload.status).to eq('resolved')
  end

  it 'ignores an inbox that was deleted' do
    expect { described_class.perform_now(0) }.not_to raise_error
  end
end
