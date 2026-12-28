require 'rails_helper'

# A flow saved before the board (a tree) and the same flow saved as a graph do
# exactly the same, step by step.
RSpec.describe Crm::Followups::Runner do
  let(:account) { create(:account) }
  let(:start) { Time.zone.parse('2026-12-01 10:00:00') }
  let(:tree) do
    [
      { 'id' => 'm1', 'type' => 'send_message', 'content' => 'um' },
      { 'id' => 'r1', 'type' => 'classify_reply', 'mode' => 'keywords', 'wait_up_to' => { 'amount' => 1, 'unit' => 'days' },
        'categories' => [{ 'key' => 'yes', 'label' => 'Quer', 'keywords' => ['sim'] }, { 'key' => 'no', 'label' => 'Não', 'keywords' => ['nao'] }],
        'branches' => {
          'yes' => [{ 'id' => 'c1', 'type' => 'condition', 'rule' => 'has_label', 'label' => 'vip',
                      'yes' => [{ 'id' => 'm2', 'type' => 'send_message', 'content' => 'vip' }], 'no' => [] }],
          'no' => [{ 'id' => 'e1', 'type' => 'end' }],
          'other' => [],
          'no_reply' => [{ 'id' => 'b1', 'type' => 'repeat', 'target_step_id' => 'm1', 'max_times' => 1 }]
        } },
      { 'id' => 'w1', 'type' => 'wait', 'amount' => 2, 'unit' => 'hours' },
      { 'id' => 'm3', 'type' => 'send_message', 'content' => 'fim' }
    ]
  end

  before do
    allow(Crm::Outbound).to receive(:enqueue).and_return([:bubble])
    allow(Crm::Funnels::EventRouter).to receive(:call)
  end

  def flow_with(steps)
    create(:crm_followup_flow, account: account, stop_on_reply: false).tap do |flow|
      flow.update_columns(steps: steps, active: true, activated_at: start) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  def run_of(flow, labels: [])
    conversation = create(:conversation, account: account)
    conversation.update_labels(labels) if labels.any?
    travel_to(start) { create(:crm_followup_run, flow: flow, conversation: conversation) }
  end

  # What happened, and what the queue said would come next, after each turn.
  def story(run, reply: nil)
    turns = Array.new(8) do |day|
      answer(run, reply, start + 23.hours) if reply && day == 1
      turn(run.reload, start + day.days)
    end
    [turns, run.events.reload.map { |event| [event.kind, event.step_id] }, run.end_reason]
  end

  def turn(run, now)
    described_class.new(run).advance!(now: now)
    upcoming = travel_to(now) { Crm::Followups::NextStep.for_runs([run.reload])[run.id] }
    [run.status, run.cursor_step_id, upcoming&.slice(:type, :at)]
  end

  def answer(run, content, now)
    message = create(:message, account: account, inbox: run.conversation.inbox, conversation: run.conversation,
                               message_type: :incoming, content: content, created_at: now)
    described_class.new(run.reload).handle_reply!(message, now: now)
  end

  {
    'nobody answers (repeats, then joins the end)' => [{}, %w[m1 r1 r1 b1 m1 r1 r1 b1 w1 w1 m3]],
    'the condition is true' => [{ reply: 'sim', labels: ['vip'] }, %w[m1 r1 r1 c1 m2 w1 w1 m3]],
    'the condition is false (empty branch)' => [{ reply: 'sim' }, %w[m1 r1 r1 c1 w1 w1 m3]],
    'the path ends' => [{ reply: 'nao' }, %w[m1 r1 r1]],
    'any other answer (empty branch)' => [{ reply: 'talvez' }, %w[m1 r1 r1 w1 w1 m3]]
  }.each do |name, (options, steps)|
    it "does the same when #{name}" do
      graph = Crm::Followups::TreeConverter.call(tree)
      stories = [tree, graph].map { |saved| story(run_of(flow_with(saved), labels: options[:labels] || []), reply: options[:reply]) }

      expect(stories.first).to eq(stories.last)
      expect(stories.first[1].filter_map(&:last)).to eq(steps)
    end
  end

  it 'goes on from the same step when the flow is saved as a graph halfway' do
    flow = flow_with(tree)
    run = run_of(flow)
    described_class.new(run).advance!(now: start)
    expect(run.reload.cursor_step_id).to eq('r1')

    flow.update!(steps: flow.graph.to_h)
    described_class.new(run.reload).advance!(now: start + 1.day)

    expect(run.events.reload.map(&:kind)).to include('no_reply', 'repeat_jump')
    expect(run.cursor_step_id).to eq('r1')
  end
end
