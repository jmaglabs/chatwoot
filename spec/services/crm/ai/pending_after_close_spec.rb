require 'rails_helper'

# Every AI call is a stub: no provider is called.
RSpec.describe Crm::Ai::PendingAfterClose do
  include ActiveJob::TestHelper

  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:job) { Crm::Ai::PendingAfterCloseJob }
  let(:resolved_at) { 3.minutes.ago }
  let(:answer) do
    Crm::Ai::Result.success(content: '{"situation":"team_promise","reason":"Ficou de ligar.","next_step":"Ligar."}', usage: nil)
  end

  before do
    create(:crm_ai_setting, :active, :with_api_key, account: account)
    allow(Crm::Ai::Client).to receive_messages(new: client, account_blocked_reason: nil)
    allow(client).to receive(:chat).and_return(answer)
  end

  def closed(target_inbox = inbox, status: :resolved, type: :incoming)
    conversation = create(:conversation, account: account, inbox: target_inbox)
    create(:message, conversation: conversation, account: account, inbox: target_inbox, message_type: type, content: 'Oi?')
    change(conversation, status: Conversation.statuses[status])
  end

  def change(conversation, **columns)
    conversation.update_columns(columns) # rubocop:disable Rails/SkipsModelValidations
    conversation
  end

  def read(conversation, at: resolved_at)
    job.perform_now(conversation.id, at.iso8601(6))
  end

  def analysis_of(conversation, **)
    CrmAiConversationAnalysis.create!(account: account, conversation: conversation, situation: 'needs_reply',
                                      last_message_id: conversation.messages.maximum(:id), analyzed_at: 1.hour.ago, **)
  end

  describe '.resolved!' do
    it 'lets go of the reading made before and asks for a new one minutes later' do
      conversation = closed
      row = analysis_of(conversation)
      at = Time.current

      freeze_time do
        expect { described_class.resolved!(conversation, at) }
          .to have_enqueued_job(job).with(conversation.id, at.iso8601(6)).at(described_class::WAIT.from_now)
      end
      expect(row.reload).to be_outdated
      expect(client).not_to have_received(:chat)
    end

    it 'keeps a reading made after it was resolved and what a person marked as done' do
      later = analysis_of(closed, analyzed_at: 1.minute.from_now)
      done = analysis_of(closed).tap { |row| row.settle!(user) }
      [later, done].each { |row| described_class.resolved!(row.conversation, Time.current) }

      expect(later.reload.settled_at).to be_nil
      expect(done.reload.settled_by).to eq(user)
    end

    it 'asks for nothing without the AI module' do
      allow(AccountModules).to receive(:enabled?).and_call_original
      allow(AccountModules).to receive(:enabled?).with(account, :ai_agents).and_return(false)
      expect { described_class.resolved!(closed, Time.current) }.not_to have_enqueued_job(job)
    end
  end

  it 'comes from the conversation being resolved, and never from it being snoozed' do
    conversation = closed(status: :open)
    listener = ->(name) { CrmAiTeamListener.instance.respond_to?(name) }
    expect([listener.call(:conversation_resolved), listener.call(:conversation_status_changed)]).to eq([true, false])

    expect { perform_enqueued_jobs(only: EventDispatcherJob) { conversation.resolved! } }.to have_enqueued_job(job).once
  end

  it 'reads it once for each time it is resolved' do
    conversation = closed
    2.times { read(conversation) }

    expect(client).to have_received(:chat).once
    expect(CrmAiConversationAnalysis.pending_conversations(account, account.conversations)).to eq([conversation])

    described_class.resolved!(conversation, 1.second.from_now)
    expect(CrmAiConversationAnalysis.pending_conversations(account, account.conversations)).to be_empty
    travel_to(4.minutes.from_now) { read(conversation, at: 3.minutes.ago) }
    expect(client).to have_received(:chat).twice
    expect(CrmAiConversationAnalysis.sole).to have_attributes(situation: 'team_promise', settled_at: nil, analyzed_by_id: nil)
  end

  it 'does not read what is open again, a group, an email, a phone call or one without the customer' do
    phone_inbox = create(:inbox, account: account)
    allow(Conversations::ChannelRule).to receive(:phone_conversation?).and_call_original
    allow(Conversations::ChannelRule).to receive(:phone_conversation?).with(have_attributes(inbox_id: phone_inbox.id)).and_return(true)
    conversations = [closed(status: :open), closed(status: :pending), closed(status: :snoozed), change(closed, group_chat: true),
                     closed(create(:channel_email, account: account).inbox), closed(phone_inbox), closed(type: :outgoing)]
    conversations.each { |conversation| read(conversation) }

    expect(client).not_to have_received(:chat)
    expect(CrmAiConversationAnalysis.count).to eq(0)
    expect { job.perform_now(0, resolved_at.iso8601(6)) }.not_to raise_error
  end

  it 'does not read what waits for a run, was marked as done or is being read now' do
    analysis_of(closed, queued_run_id: 1)
    done = analysis_of(closed).tap { |row| row.settle!(user) }
    CrmAiConversationAnalysis.find_each { |row| read(row.conversation) }
    busy = closed
    key = format(Redis::Alfred::CRM_CONVERSATION_ANALYSIS_MUTEX, conversation_id: busy.id)
    Redis::LockManager.new.lock(key, 1.minute)
    read(busy)
    Redis::LockManager.new.unlock(key)
    expect(client).not_to have_received(:chat)

    # The customer wrote again and it was resolved once more: it counts again.
    create(:message, conversation: done.conversation, account: account, inbox: inbox, content: 'E agora?')
    read(change(done.conversation, status: Conversation.statuses[:resolved]))
    expect(done.reload).to have_attributes(situation: 'team_promise', settled_at: nil, settled_by_id: nil)
  end

  it 'calls nothing with the AI off or without a main AI' do
    allow(Crm::Ai::Client).to receive(:account_blocked_reason).and_return(:over_budget)
    read(closed)
    allow(Crm::Ai::Client).to receive(:account_blocked_reason).and_return(nil)
    CrmAiSetting.find_by!(account_id: account.id).update!(ai_chain: [])
    read(closed)

    expect(client).not_to have_received(:chat)
  end

  it 'stops at the ceiling of the day, that the readings of a run do not use' do
    stub_const("#{described_class}::DAILY_LIMIT", 1)
    run = CrmAiBackgroundRun.create!(account: account, kind: 'pending_analysis', status: 'ok', started_at: Time.current)
    create(:crm_ai_usage, account: account, feature: 'pending_analysis', background_run_id: run.id)
    create(:crm_ai_usage, account: account, feature: 'pending_analysis', created_at: 25.hours.ago)
    read(closed)
    expect(client).to have_received(:chat).once

    create(:crm_ai_usage, account: account, feature: 'pending_analysis')
    read(closed)
    expect(client).to have_received(:chat).once
  end

  it 'tries again only when the provider asks to slow down, at most three times' do
    conversation = closed
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('rate_limited', usage: nil))
    at = resolved_at.iso8601(6)
    expect { job.perform_now(conversation.id, at) }.to have_enqueued_job(job).with(conversation.id, at, 2)
    expect { job.perform_now(conversation.id, at, 3) }.not_to have_enqueued_job(job)

    allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('timeout', usage: nil))
    expect { job.perform_now(closed.id, at) }.not_to have_enqueued_job(job)
    allow(client).to receive(:chat).and_raise(StandardError, 'boom')
    expect { job.perform_now(closed.id, at) }.not_to have_enqueued_job(job)
  end
end
