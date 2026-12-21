require 'rails_helper'

RSpec.describe Crm::Followups::Runner do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account, name: 'Loja') }
  let(:contact) { create(:contact, account: account, name: 'Ana Ribeiro') }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact) }
  let(:steps) { [] }
  let(:stop_on_reply) { true }
  let(:flow) { create(:crm_followup_flow, :active, account: account, steps: steps, stop_on_reply: stop_on_reply) }
  let(:start) { Time.zone.parse('2026-12-01 10:00:00') }
  let(:run) do
    travel_to(start) do
      create(:crm_followup_run, flow: flow, conversation: conversation, cursor: { 'step_id' => flow.tree.first_step_id })
    end
  end

  before do
    allow(Crm::Outbound).to receive(:enqueue).and_return([:bubble])
    allow(Crm::Outbound).to receive(:cancel)
    allow(Crm::Funnels::EventRouter).to receive(:call)
  end

  def advance(at = start)
    described_class.new(run).advance!(now: at)
    run.reload
  end

  def reply(content, at)
    message = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                               content: content, created_at: at)
    described_class.new(run.reload).handle_reply!(message, now: at)
    run.reload
  end

  def kinds
    run.events.reload.map(&:kind)
  end

  def wait(id, amount = 1, unit = 'days')
    { 'id' => id, 'type' => 'wait', 'amount' => amount, 'unit' => unit }
  end

  def say(id, content = "msg #{id}")
    { 'id' => id, 'type' => 'send_message', 'content' => content }
  end

  def classify(id, wait_days: 2, mode: 'keywords', branches: {})
    {
      'id' => id, 'type' => 'classify_reply', 'mode' => mode, 'wait_up_to' => { 'amount' => wait_days, 'unit' => 'days' },
      'categories' => [
        { 'key' => 'yes', 'label' => 'Quer', 'keywords' => %w[sim quero] },
        { 'key' => 'no', 'label' => 'Não quer', 'keywords' => ['nao', 'não quero mais'] }
      ],
      'branches' => { 'yes' => [], 'no' => [], 'other' => [], 'no_reply' => [] }.merge(branches)
    }
  end

  describe 'send_message' do
    let(:steps) { [say('m1', 'Oi {{contact.first_name}} , aqui é da {{inbox.name}}!')] }

    it 'queues the rendered message through Crm::Outbound with no sender and completes' do
      advance

      expect(Crm::Outbound).to have_received(:enqueue)
        .with(conversation: conversation, content: 'Oi Ana, aqui é da Loja!', source_type: 'followup', source_id: run.id)
      expect(run).to have_attributes(status: 'completed', end_reason: 'flow_finished', ended_at: start)
      expect(kinds).to eq(%w[message_queued completed])
      expect(run.events.first.detail).to include('preview' => 'Oi Ana, aqui é da Loja!', 'bubbles' => 1)
    end

    it 'tells the event router when the customer never replied' do
      advance

      expect(Crm::Funnels::EventRouter).to have_received(:call).with(event: 'followup_no_reply', conversation: conversation)
    end
  end

  describe 'outbound integration' do
    let(:steps) { [say('m1', 'Oi {{contact.first_name}}!'), wait('w1'), say('m2', 'Ainda por aí?')] }

    before do
      allow(Crm::Outbound).to receive(:enqueue).and_call_original
      allow(Crm::Outbound).to receive(:cancel).and_call_original
    end

    it 'queues real bubbles for the run and cancels the waiting ones when the customer replies' do
      advance

      queued = CrmOutboundMessage.where(source_type: 'followup', source_id: run.id)
      expect(queued.pluck(:content, :conversation_id, :sender_id)).to eq([['Oi Ana!', conversation.id, nil]])
      expect(Crm::OutboundDeliveryJob).to have_been_enqueued.with(queued.first.id)

      reply('oi', start + 1.minute)

      expect(run.status).to eq('cancelled')
      expect(queued.first.reload.status).to eq('cancelled')
    end
  end

  describe 'wait' do
    let(:steps) { [wait('w1', 2, 'hours'), say('m1')] }

    it 'waits, ignores early wake-ups and goes on when the time is up' do
      advance
      expect(run).to have_attributes(status: 'waiting', wake_at: start + 2.hours, cursor_step_id: 'w1')
      expect(Crm::Outbound).not_to have_received(:enqueue)

      advance(start + 1.hour)
      expect(run.status).to eq('waiting')

      advance(start + 2.hours)
      expect(run.status).to eq('completed')
      expect(kinds).to eq(%w[wait_started wait_finished message_queued completed])
      expect(Crm::Outbound).to have_received(:enqueue).once
    end

    it 'is idempotent once the run ended' do
      advance
      advance(start + 2.hours)
      advance(start + 3.hours)

      expect(Crm::Outbound).to have_received(:enqueue).once
      expect(kinds.count('completed')).to eq(1)
    end
  end

  describe 'condition' do
    let(:steps) do
      [{ 'id' => 'c1', 'type' => 'condition', 'rule' => 'has_label', 'label' => 'vip',
         'yes' => [say('vip')], 'no' => [say('normal'), { 'id' => 'e1', 'type' => 'end' }] }, say('after')]
    end

    it 'follows the "no" path' do
      advance

      expect(run.events.where(kind: 'message_queued').pluck(:step_id)).to eq(['normal'])
      expect(run.end_reason).to eq('end_step')
      expect(run.events.find_by(kind: 'condition_checked').detail).to eq('rule' => 'has_label', 'result' => false)
    end

    it 'follows the "yes" path and continues after the condition' do
      conversation.add_labels(['vip'])

      advance

      expect(run.events.where(kind: 'message_queued').pluck(:step_id)).to eq(%w[vip after])
      expect(run.end_reason).to eq('flow_finished')
    end

    context 'with the replied rule' do
      let(:stop_on_reply) { false }
      let(:steps) do
        [wait('w1'), { 'id' => 'c1', 'type' => 'condition', 'rule' => 'replied', 'yes' => [say('thanks')], 'no' => [say('nudge')] }]
      end

      it 'sees replies sent after the run started' do
        advance
        reply('oi', start + 1.hour)
        advance(start + 1.day)

        expect(run.events.where(kind: 'message_queued').pluck(:step_id)).to eq(['thanks'])
        expect(Crm::Funnels::EventRouter).not_to have_received(:call)
      end
    end

    context 'with in_stage and conversation_status' do
      let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
      let(:steps) do
        [{ 'id' => 'c1', 'type' => 'condition', 'rule' => 'in_stage', 'funnel_id' => funnel.id,
           'stage_id' => funnel.stages.second.id, 'yes' => [say('in_stage')], 'no' => [] },
         { 'id' => 'c2', 'type' => 'condition', 'rule' => 'conversation_status', 'status' => 'open',
           'yes' => [say('open')], 'no' => [] }]
      end

      it 'checks the card stage and the conversation status' do
        create(:crm_task, funnel: funnel, stage: funnel.stages.second, conversation: conversation)

        advance

        expect(run.events.where(kind: 'message_queued').pluck(:step_id)).to eq(%w[in_stage open])
      end
    end
  end

  describe 'classify_reply' do
    let(:steps) do
      [say('ask'), classify('r1', branches: { 'yes' => [say('great')], 'no' => [say('ok_bye')],
                                              'other' => [say('human')], 'no_reply' => [say('still_there')] })]
    end

    it 'waits for the reply up to the configured time' do
      advance

      expect(run).to have_attributes(status: 'waiting', wake_at: start + 2.days, cursor_step_id: 'r1')
      expect(kinds).to eq(%w[message_queued reply_awaited])
    end

    it 'classifies by keyword ignoring case and accents and follows the branch' do
      advance
      reply('NAO QUERO MAIS, obrigado', start + 3.hours)

      expect(run.status).to eq('completed')
      expect(run.events.where(kind: 'message_queued').pluck(:step_id)).to eq(%w[ask ok_bye])
      expect(run.events.find_by(kind: 'reply_classified').detail).to include('category' => 'no', 'label' => 'Não quer', 'mode' => 'keywords')
      expect(run.state).to include('last_category' => 'no')
      expect(Crm::Funnels::EventRouter).not_to have_received(:call)
    end

    it 'only matches whole words' do
      advance
      reply('Assim fica difícil', start + 3.hours)

      expect(run.events.where(kind: 'message_queued').pluck(:step_id)).to eq(%w[ask human])
    end

    it 'takes the no_reply path when nobody answers in time' do
      advance
      advance(start + 2.days)

      expect(kinds).to eq(%w[message_queued reply_awaited no_reply message_queued completed])
      expect(run.events.where(kind: 'message_queued').pluck(:step_id)).to eq(%w[ask still_there])
      expect(Crm::Funnels::EventRouter).to have_received(:call).with(event: 'followup_no_reply', conversation: conversation)
    end

    it 'does not cancel the run for messages in the same burst as the classified reply' do
      flow.update!(steps: [classify('r1', branches: { 'yes' => [wait('w2', 1, 'hours'), say('later')] })])
      advance
      reply('sim', start + 1.hour)
      reply('quero sim, pode mandar', start + 1.hour + 30.seconds)

      expect(run.status).to eq('waiting')

      reply('e o preço?', start + 1.hour + 10.minutes)
      expect(run).to have_attributes(status: 'cancelled', end_reason: 'customer_replied')
    end

    context 'with the ai mode' do
      let(:steps) do
        [classify('r1', mode: 'ai', branches: { 'yes' => [say('great')], 'no' => [say('ok_bye')], 'other' => [say('human')] })]
      end
      let(:client) { instance_double(Crm::Ai::Client) }

      before { allow(Crm::Ai::Client).to receive(:new).and_return(client) }

      def ai_answers(result)
        allow(client).to receive(:chat).and_return(result)
      end

      it 'follows the category read by the AI' do
        ai_answers(Crm::Ai::Result.success(content: '{"category":"no"}', usage: nil))
        advance
        reply('acho que vou deixar pra depois', start + 1.hour)

        expect(run.events.where(kind: 'message_queued').pluck(:step_id)).to eq(['ok_bye'])
        expect(run.events.find_by(kind: 'reply_classified').detail)
          .to include('category' => 'no', 'label' => 'Não quer', 'mode' => 'ai', 'ai' => 'ok')
        expect(Crm::Ai::Client).to have_received(:new)
          .with(account: account, feature: 'classify_reply', source: flow, conversation: conversation)
      end

      it 'takes "other" when the AI says none fits' do
        ai_answers(Crm::Ai::Result.success(content: '{"category":"other"}', usage: nil))
        advance
        reply('sim, mas qual o horário?', start + 1.hour)

        expect(run.events.where(kind: 'message_queued').pluck(:step_id)).to eq(['human'])
      end

      it 'falls back to the keywords when the AI is blocked' do
        ai_answers(Crm::Ai::Result.blocked(:provider_missing, usage: nil))
        advance
        reply('sim', start + 1.hour)

        expect(run.events.where(kind: 'message_queued').pluck(:step_id)).to eq(['great'])
        expect(run.events.find_by(kind: 'reply_classified').detail)
          .to include('category' => 'yes', 'ai' => 'blocked', 'ai_reason' => 'provider_missing', 'fallback' => 'keywords')
      end

      it 'falls back to "other" when the AI fails and no keyword matches' do
        ai_answers(Crm::Ai::Result.failure('timeout', usage: nil))
        advance
        reply('talvez', start + 1.hour)

        expect(run.events.where(kind: 'message_queued').pluck(:step_id)).to eq(['human'])
        expect(run.events.find_by(kind: 'reply_classified').detail).to include('ai' => 'error', 'ai_reason' => 'timeout')
      end

      it 'does not call the AI for replies the step is not waiting for' do
        ai_answers(Crm::Ai::Result.success(content: '{"category":"yes"}', usage: nil))
        advance
        reply('antigo', start - 1.hour)

        expect(client).not_to have_received(:chat)
        expect(run.status).to eq('waiting')
      end

      it 'ignores a reading made for another step and decides by the keywords' do
        ai_answers(Crm::Ai::Result.success(content: '{"category":"no"}', usage: nil))
        advance
        message = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                                   content: 'sim', created_at: start + 1.hour)
        runner = described_class.new(run.reload)
        stale = { step_id: 'outro', outcome: Crm::Followups::AiClassifier::Outcome.new(category: 'no', status: 'ok') }
        allow(runner).to receive(:read_with_ai).and_return(stale)
        runner.handle_reply!(message, now: start + 1.hour)

        expect(run.reload.events.where(kind: 'message_queued').pluck(:step_id)).to eq(['great'])
        expect(run.events.find_by(kind: 'reply_classified').detail)
          .to include('category' => 'yes', 'ai' => 'error', 'ai_reason' => 'not_read', 'fallback' => 'keywords')
      end

      it 'does not call the AI again when the job retries' do
        ai_answers(Crm::Ai::Result.success(content: '{"category":"no"}', usage: nil))
        advance
        message = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                                   content: 'sim', created_at: start + 1.hour)
        described_class.new(run.reload).handle_reply!(message, now: start + 1.hour, use_ai: false)

        expect(client).not_to have_received(:chat)
        expect(run.reload.events.find_by(kind: 'reply_classified').detail)
          .to include('category' => 'yes', 'ai' => 'skipped', 'ai_reason' => 'retry', 'fallback' => 'keywords')
      end

      it 'goes through the real AI client checks: without a budget it reads by keywords' do
        allow(Crm::Ai::Client).to receive(:new).and_call_original
        advance
        reply('não quero mais', start + 1.hour)

        expect(run.events.where(kind: 'message_queued').pluck(:step_id)).to eq(['ok_bye'])
        expect(run.events.find_by(kind: 'reply_classified').detail).to include('ai' => 'blocked', 'ai_reason' => 'provider_missing')
      end
    end
  end

  describe 'stop on reply' do
    let(:steps) { [wait('w1'), say('m1')] }

    it 'cancels the run and its queued messages when the customer answers' do
      advance
      reply('oi, voltei', start + 2.hours)

      expect(run).to have_attributes(status: 'cancelled', end_reason: 'customer_replied', wake_at: nil)
      expect(Crm::Outbound).to have_received(:cancel).with(source_type: 'followup', source_id: run.id)
      advance(start + 2.days)
      expect(Crm::Outbound).not_to have_received(:enqueue)
    end

    it 'ignores messages older than the run' do
      advance
      reply('antigo', start - 1.hour)

      expect(run.status).to eq('waiting')
    end

    context 'when switched off' do
      let(:stop_on_reply) { false }

      it 'keeps going' do
        advance
        reply('oi', start + 2.hours)
        advance(start + 1.day)

        expect(run.status).to eq('completed')
        expect(Crm::Outbound).to have_received(:enqueue).once
      end
    end
  end

  describe 'replies while the Follow-ups module is off (paused)' do
    def paused_reply(content, at)
      message = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                                 content: content, created_at: at)
      described_class.new(run.reload).handle_reply!(message, now: at, paused: true)
      run.reload
    end

    context 'with stop on reply' do
      let(:steps) { [wait('w1'), say('m1')] }

      it 'cancels the run and sends nothing when the module is back on' do
        advance
        paused_reply('oi, voltei', start + 2.hours)

        expect(run).to have_attributes(status: 'cancelled', end_reason: 'customer_replied', wake_at: nil)
        advance(start + 2.days)
        expect(Crm::Outbound).not_to have_received(:enqueue)
      end
    end

    context 'with a step waiting for the reply' do
      let(:steps) do
        [say('ask'), classify('r1', mode: 'ai', branches: { 'yes' => [say('great')], 'no_reply' => [say('still_there')] })]
      end

      before { allow(Crm::Ai::Client).to receive(:new) }

      it 'classifies the reply by keywords without AI, sends nothing yet and follows the branch once resumed' do
        advance
        paused_reply('sim', start + 3.hours)

        expect(run).to have_attributes(status: 'waiting', wake_at: start + 3.hours, cursor_step_id: 'great')
        expect(run.events.where(kind: 'message_queued').pluck(:step_id)).to eq(['ask'])
        expect(run.events.find_by(kind: 'reply_classified').detail)
          .to include('category' => 'yes', 'ai' => 'skipped', 'ai_reason' => 'module_off', 'fallback' => 'keywords')
        expect(Crm::Ai::Client).not_to have_received(:new)

        advance(start + 3.days)

        expect(run.status).to eq('completed')
        expect(kinds).not_to include('no_reply')
        expect(run.events.where(kind: 'message_queued').pluck(:step_id)).to eq(%w[ask great])
      end
    end
  end

  describe 'pause and resume by a person' do
    let(:steps) { [wait('w1', 4, 'hours'), say('m1')] }
    let(:user) { create(:user, account: account, name: 'Bia') }

    def pause(at)
      described_class.new(run.reload).pause!(user: user, now: at)
    end

    def resume(at)
      described_class.new(run.reload).resume!(user: user, now: at)
    end

    it 'stops the clock and gives back the time that was left' do
      advance
      pause(start + 1.hour)
      advance(start + 1.week)
      expect(Crm::Outbound).not_to have_received(:enqueue)

      resume(start + 1.week)
      expect(run.reload).to have_attributes(status: 'waiting', paused_at: nil, wake_at: start + 1.week + 3.hours)

      advance(start + 1.week + 3.hours)
      expect(Crm::Outbound).to have_received(:enqueue).once
      expect(kinds).to eq(%w[wait_started paused resumed wait_finished message_queued completed])
      expect(run.events.find_by(kind: 'paused').detail).to eq('user' => 'Bia')
    end

    it 'leaves the paused run out of the due ones' do
      advance
      expect(pause(start + 1.hour)).to be(true)
      expect(run.reload).to be_paused
      expect(CrmFollowupRun.due(start + 1.week)).to be_empty
      expect(resume(start + 1.week)).to be(true)
    end

    it 'goes on right away when the time was already over' do
      advance
      pause(start + 5.hours)
      resume(start + 6.hours)

      expect(run.reload.wake_at).to eq(start + 6.hours)
      expect(Crm::Followups::AdvanceJob).to have_been_enqueued.with(run.id)
    end

    it 'refuses to pause twice, to resume what is not paused and to touch an ended run' do
      advance
      expect(resume(start)).to be(false)
      pause(start)
      expect(pause(start + 1.hour)).to be(false)
      expect(run.reload.paused_at).to eq(start)

      described_class.new(run).cancel!('cancelled_by_agent')
      expect(run.reload).to have_attributes(status: 'cancelled', paused_at: nil)
      expect(pause(start + 2.hours)).to be(false)
      expect(resume(start + 2.hours)).to be(false)
    end

    it 'still ends when the customer replies' do
      advance
      pause(start + 1.hour)
      reply('oi', start + 2.hours)

      expect(run).to have_attributes(status: 'cancelled', end_reason: 'customer_replied')
    end

    context 'when it waits for a reply' do
      let(:steps) { [classify('c1', branches: { 'yes' => [say('ok')] })] }

      it 'reads the reply, stays on hold and goes on when resumed' do
        advance
        pause(start + 1.hour)
        reply('sim', start + 2.hours)

        expect(run).to be_paused
        expect(run.cursor_step_id).to eq('ok')
        expect(Crm::Outbound).not_to have_received(:enqueue)

        resume(start + 5.hours)
        advance(start + 5.hours)
        expect(run.events.where(kind: 'message_queued').pluck(:step_id)).to eq(['ok'])
      end
    end
  end

  describe 'repeat' do
    let(:steps) do
      [say('nudge'), wait('w1', 1, 'hours'),
       { 'id' => 'rp', 'type' => 'repeat', 'target_step_id' => 'nudge', 'max_times' => 2 }, say('last')]
    end

    it 'goes back up to max_times and then continues' do
      advance
      advance(start + 1.hour)
      advance(start + 2.hours)
      advance(start + 3.hours)

      expect(run.status).to eq('completed')
      expect(run.events.where(kind: 'message_queued').pluck(:step_id)).to eq(%w[nudge nudge nudge last])
      expect(run.repeat_counts).to eq('rp' => 2)
      expect(kinds.count('repeat_jump')).to eq(2)
      expect(kinds).to include('repeat_exhausted')
    end
  end

  describe 'action' do
    let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
    let(:agent) { create(:user, account: account, role: :agent) }

    def action(id, attributes)
      { 'id' => id, 'type' => 'action' }.merge(attributes)
    end

    context 'with every action' do
      let(:steps) do
        [action('a1', 'kind' => 'move_stage', 'funnel_id' => funnel.id, 'stage_id' => funnel.stages.second.id),
         action('a2', 'kind' => 'add_label', 'label' => 'sem_resposta'),
         action('a3', 'kind' => 'assign', 'user_id' => agent.id),
         action('a4', 'kind' => 'handoff_alert', 'title' => 'Cliente sumiu'),
         action('a5', 'kind' => 'resolve')]
      end
      # Saved before "resolve" moved to the macros: it goes on working.
      let(:flow) { build(:crm_followup_flow, :active, account: account, steps: steps).tap { |old| old.save!(validate: false) } }

      before { create(:inbox_member, inbox: inbox, user: agent) }

      it 'acts on the conversation of the run' do
        advance

        task = CrmTask.find_by(conversation_id: conversation.id)
        expect(task).to have_attributes(funnel_id: funnel.id, stage_id: funnel.stages.second.id, account_id: account.id)
        conversation.reload
        expect(conversation.label_list).to include('sem_resposta')
        expect(conversation.assignee).to eq(agent)
        expect(conversation).to be_resolved
        # The alert was raised; resolving the conversation right after gives it back to the AI.
        expect(CrmAiHandoff.find_by(conversation_id: conversation.id))
          .to have_attributes(account_id: account.id, reason: 'followup', status: 'released', crm_ai_agent_id: nil,
                              summary: "Cliente sumiu (follow-up \"#{flow.name}\")")
        expect(kinds.count('action_done')).to eq(5)
        expect(run.status).to eq('completed')
      end
    end

    context 'with an "open a case" step saved before cases became AI-only' do
      let(:steps) { [say('m1')] }

      before do
        legacy = [action('a1', 'kind' => 'open_case', 'title' => 'Cliente sumiu'), say('m2')]
        flow.update_columns(steps: legacy) # rubocop:disable Rails/SkipsModelValidations
      end

      it 'raises a handoff alert instead of a case, once per conversation, and goes on' do
        advance

        expect(SupportCase.where(conversation_id: conversation.id)).to be_empty
        expect(CrmAiHandoff.where(conversation_id: conversation.id).pluck(:reason, :status)).to eq([%w[followup open]])
        expect(run.events.find_by(kind: 'action_done').detail).to include('kind' => 'handoff_alert', 'title' => 'Cliente sumiu', 'created' => true)
        expect(run.events.where(kind: 'message_queued').pluck(:step_id)).to eq(['m2'])
      end

      it 'creates nothing new when the conversation already waits for a person' do
        CrmAiHandoff.create!(account: account, conversation: conversation, reason: 'customer_asked', status: 'open')
        advance

        expect(CrmAiHandoff.where(conversation_id: conversation.id).count).to eq(1)
        expect(run.events.find_by(kind: 'action_done').detail).to include('kind' => 'handoff_alert', 'created' => false)
      end

      it 'fails the step when the AI agents module is off' do
        account.disable_features!('ai_agents')
        advance

        expect(CrmAiHandoff.where(conversation_id: conversation.id)).to be_empty
        expect(run.events.find_by(kind: 'action_failed').detail).to include('kind' => 'open_case', 'error' => 'module_disabled')
      end
    end

    context 'when the action cannot be done' do
      let(:steps) do
        [action('a1', 'kind' => 'move_stage', 'funnel_id' => funnel.id, 'stage_id' => funnel.stages.second.id), say('m1')]
      end

      it 'records the failure and goes on' do
        flow
        funnel.stages.second.update_columns(funnel_id: create(:crm_funnel, account: account).id) # rubocop:disable Rails/SkipsModelValidations

        advance

        expect(run.events.find_by(kind: 'action_failed').detail).to include('kind' => 'move_stage', 'error' => 'stage_missing')
        expect(run.status).to eq('completed')
        expect(Crm::Outbound).to have_received(:enqueue).once
      end
    end

    context 'with a team' do
      let(:team) { create(:team, account: account) }
      let(:steps) { [action('a1', 'kind' => 'assign', 'team_id' => team.id)] }

      it 'assigns the team' do
        advance

        expect(conversation.reload.team).to eq(team)
      end
    end
  end

  describe 'safety' do
    let(:steps) { [wait('w1'), say('m1')] }

    it 'cancels the run when the flow was switched off' do
      advance
      flow.update_columns(active: false) # rubocop:disable Rails/SkipsModelValidations
      advance(start + 1.day)

      expect(run).to have_attributes(status: 'cancelled', end_reason: 'flow_deactivated')
      expect(Crm::Outbound).not_to have_received(:enqueue)
    end

    it 'fails the run when its step was removed from the flow' do
      advance
      flow.update!(steps: [say('other')])
      advance(start + 1.day)

      expect(run).to have_attributes(status: 'failed', end_reason: 'step_removed')
    end

    it 'never works on a conversation of another account' do
      run.update_columns(conversation_id: create(:conversation).id) # rubocop:disable Rails/SkipsModelValidations

      advance

      expect(run).to have_attributes(status: 'failed', end_reason: 'account_mismatch')
      expect(Crm::Outbound).not_to have_received(:enqueue)
    end

    it 'cancels on request and cancels the queued messages' do
      advance
      described_class.new(run).cancel!('cancelled_by_agent')

      expect(run.reload).to have_attributes(status: 'cancelled', end_reason: 'cancelled_by_agent')
      expect(Crm::Outbound).to have_received(:cancel).with(source_type: 'followup', source_id: run.id)
    end
  end
end
