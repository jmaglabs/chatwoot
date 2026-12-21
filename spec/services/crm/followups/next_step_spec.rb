require 'rails_helper'

RSpec.describe Crm::Followups::NextStep do
  let(:account) { create(:account) }
  let(:contact) { create(:contact, account: account, name: 'Ana Ribeiro') }
  let(:conversation) { create(:conversation, account: account, contact: contact) }
  let(:now) { Time.zone.parse('2026-12-01 10:00:00') }

  def next_step(steps, **attributes)
    flow = create(:crm_followup_flow, :active, account: account, steps: steps)
    run = create(:crm_followup_run, flow: flow, conversation: conversation, **attributes)
    travel_to(now) { described_class.for_runs([run])[run.id] }
  end

  def wait(id, amount = 1)
    { 'id' => id, 'type' => 'wait', 'amount' => amount, 'unit' => 'days' }
  end

  def say(id)
    { 'id' => id, 'type' => 'send_message', 'content' => 'Oi {{contact.first_name}}' }
  end

  def waiting_at(id, wake_at, state = {})
    { status: :waiting, wake_at: wake_at, cursor: { 'step_id' => id }, state: { 'pending_step_id' => id }.merge(state) }
  end

  it 'is the message after the current wait, with its text and time' do
    expect(next_step([wait('w1'), say('m1')], **waiting_at('w1', now + 3.hours)))
      .to eq(type: 'send_message', preview: 'Oi Ana', awaiting_reply: false, window_closed: false, at: now + 3.hours)
  end

  it 'adds up the waits that follow and counts the repeats already done' do
    repeat = { 'id' => 'r1', 'type' => 'repeat', 'target_step_id' => 'w1', 'max_times' => 2 }
    steps = [wait('w1'), wait('w2', 2), { 'id' => 'a1', 'type' => 'action', 'kind' => 'add_label', 'label' => 'vip' }]
    expect(next_step(steps, **waiting_at('w1', now + 3.hours))).to include(type: 'action', action: 'add_label', at: now + 3.hours + 2.days)

    steps = [wait('w1'), repeat, say('m1')]
    expect(next_step(steps, **waiting_at('w1', now + 1.hour))).to include(type: 'send_message', at: now + 1.hour + 2.days)
    expect(next_step(steps, repeat_counts: { 'r1' => 2 }, conversation: create(:conversation, account: account),
                            **waiting_at('w1', now + 1.hour))).to include(at: now + 1.hour)
  end

  it 'is what happens without an answer while the run waits for the customer' do
    classify = { 'id' => 'c1', 'type' => 'classify_reply', 'mode' => 'keywords', 'wait_up_to' => { 'amount' => 2, 'unit' => 'days' },
                 'categories' => [{ 'key' => 'yes', 'label' => 'Quer', 'keywords' => ['sim'] }],
                 'branches' => { 'yes' => [{ 'id' => 'e1', 'type' => 'end' }], 'other' => [], 'no_reply' => [say('m2')] } }

    expect(next_step([classify], **waiting_at('c1', now + 1.day, 'awaiting_reply_since' => now.iso8601)))
      .to include(type: 'send_message', awaiting_reply: true, at: now + 1.day)
  end

  it 'gives the time left instead of a date while paused' do
    step = next_step([wait('w1'), say('m1')], paused_at: now - 1.day, **waiting_at('w1', now - 20.hours))

    expect(step).to include(type: 'send_message', at: nil, remaining: 4.hours.to_i)
  end

  it 'has no time left while paused when the next step is already due, however long the pause' do
    steps = [wait('w1'), say('m1'), wait('w2'), say('m2')]
    due = { status: :waiting, wake_at: now - 5.hours, paused_at: now - 5.hours }

    expect(next_step(steps, cursor: { 'step_id' => 'm1' }, **due)).to include(type: 'send_message', at: nil, remaining: 0)
    other = create(:conversation, account: account)
    expect(next_step(steps, conversation: other, cursor: { 'step_id' => 'w2' }, **due)).to include(type: 'send_message', remaining: 1.day.to_i)
    expect(next_step(steps, conversation: create(:conversation, account: account), cursor: {}, **due)).to include(type: 'end', remaining: 0)
  end

  it 'agrees with what happens on resume after the customer answered during the pause' do
    classify = { 'id' => 'c1', 'type' => 'classify_reply', 'mode' => 'keywords', 'wait_up_to' => { 'amount' => 2, 'unit' => 'days' },
                 'categories' => [{ 'key' => 'yes', 'label' => 'Quer', 'keywords' => ['sim'] }],
                 'branches' => { 'yes' => [say('m1')], 'other' => [], 'no_reply' => [] } }
    flow = create(:crm_followup_flow, :active, account: account, steps: [classify])
    run = create(:crm_followup_run, flow: flow, conversation: conversation, created_at: now,
                                    **waiting_at('c1', now + 1.day, 'awaiting_reply_since' => now.iso8601))
    Crm::Followups::Runner.new(run).pause!(now: now + 1.hour)
    reply = travel_to(now + 2.hours) do
      create(:message, account: account, inbox: conversation.inbox, conversation: conversation, message_type: :incoming, content: 'sim')
    end
    Crm::Followups::Runner.new(run.reload).handle_reply!(reply, now: now + 2.hours)

    travel_to(now + 9.hours) do
      expect(described_class.for_runs([run.reload])[run.id]).to include(type: 'send_message', at: nil, remaining: 0)
      Crm::Followups::Runner.new(run).resume!
      expect(run.reload.wake_at).to eq(Time.current)
    end
  end

  it 'is the message already in the sending queue, when there is one' do
    flow = create(:crm_followup_flow, :active, account: account)
    run = create(:crm_followup_run, flow: flow, conversation: conversation, status: :waiting, wake_at: now, cursor: {})
    CrmOutboundMessage.create!(account: account, inbox: conversation.inbox, conversation: conversation, content: 'Na fila',
                               source_type: 'followup', source_id: run.id, scheduled_at: now + 2.hours)

    expect(described_class.for_runs([run])[run.id]).to include(type: 'send_message', preview: 'Na fila', at: now + 2.hours)
  end

  it 'ends with "end" and has nothing to say about an ended run or a removed step' do
    expect(next_step([wait('w1')], **waiting_at('w1', now + 1.hour))).to include(type: 'end', at: now + 1.hour)
    other = create(:conversation, account: account)
    expect(next_step([wait('w1')], conversation: other, status: :completed)).to be_nil
    expect(next_step([wait('w1')], conversation: other, cursor: { 'step_id' => 'gone' })).to be_nil
  end

  describe 'WhatsApp service window' do
    let(:channel) { create(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false) }
    let(:conversation) { create(:conversation, account: account, inbox: channel.inbox, contact: contact) }

    it 'warns when the window will be closed at the time of the message' do
      travel_to(now - 1.hour) { create(:message, account: account, inbox: channel.inbox, conversation: conversation, message_type: :incoming) }
      steps = [wait('w1'), say('m1')]

      expect(next_step(steps, **waiting_at('w1', now + 2.hours))).to include(window_closed: false)
      expect(next_step(steps, **waiting_at('w1', now + 2.days))).to include(window_closed: true)
    end

    it 'counts the time left from now while paused' do
      travel_to(now - 20.hours) { create(:message, account: account, inbox: channel.inbox, conversation: conversation, message_type: :incoming) }
      paused = { paused_at: now - 10.hours }

      expect(next_step([wait('w1'), say('m1')], **waiting_at('w1', now - 8.hours), **paused)).to include(window_closed: false)
      expect(next_step([wait('w1'), say('m1')], **waiting_at('w1', now - 4.hours), **paused)).to include(window_closed: true)
    end
  end
end
