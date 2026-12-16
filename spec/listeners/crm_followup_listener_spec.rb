require 'rails_helper'

describe CrmFollowupListener do
  include ActiveJob::TestHelper

  let(:listener) { described_class.instance }
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
  let(:stage) { funnel.stages.second }

  def event(name, data)
    Events::Base.new(name, Time.zone.now, data)
  end

  def flow_for(trigger_type, config = {}, active: true)
    create(:crm_followup_flow, account: account, trigger_type: trigger_type, trigger_config: config, active: active)
  end

  describe 'stage_entered' do
    let!(:flow) { flow_for('stage_entered', { 'funnel_id' => funnel.id, 'stage_id' => stage.id }) }
    let(:task) { create(:crm_task, funnel: funnel, stage: stage, conversation: conversation) }

    it 'starts the flow when a card enters the stage' do
      expect do
        listener.crm_task_stage_changed(event('crm.task_stage_changed', task: task, account: account))
      end.to change(CrmFollowupRun, :count).by(1)

      expect(CrmFollowupRun.last).to have_attributes(flow_id: flow.id, conversation_id: conversation.id, start_reason: 'stage_entered',
                                                     status: 'running', contact_id: conversation.contact_id)
      expect(Crm::Followups::AdvanceJob).to have_been_enqueued.with(CrmFollowupRun.last.id)
    end

    it 'starts on cards created in the stage, only once per conversation while active' do
      listener.crm_task_created(event('crm.task_created', task: task, account: account))
      listener.crm_task_created(event('crm.task_created', task: task, account: account))

      expect(CrmFollowupRun.where(flow: flow).count).to eq(1)
    end

    it 'ignores other stages, cards without conversation, inactive flows and the flow that moved the card' do
      other = create(:crm_task, funnel: funnel, stage: funnel.stages.first, conversation: create(:conversation, account: account))
      loose = create(:crm_task, funnel: funnel, stage: stage)
      listener.crm_task_stage_changed(event('crm.task_stage_changed', task: other, account: account))
      listener.crm_task_stage_changed(event('crm.task_stage_changed', task: loose, account: account))
      listener.crm_task_stage_changed(event('crm.task_stage_changed', task: task, account: account, performed_by: flow))
      flow.update!(active: false)
      listener.crm_task_stage_changed(event('crm.task_stage_changed', task: task, account: account))

      expect(CrmFollowupRun.count).to eq(0)
    end

    it 'only counts cards that entered the stage after the flow was turned on' do
      flow.update!(active: false)
      queued_before = Events::Base.new('crm.task_stage_changed', Time.zone.now, task: task, account: account)
      travel(1.minute) { flow.update!(active: true) }

      listener.crm_task_stage_changed(queued_before)
      expect(CrmFollowupRun.count).to eq(0)

      travel(2.minutes) do
        listener.crm_task_stage_changed(Events::Base.new('crm.task_stage_changed', Time.zone.now.iso8601(6), task: task, account: account))
      end
      expect(CrmFollowupRun.pluck(:flow_id)).to eq([flow.id])
    end
  end

  describe 'case_opened' do
    it 'starts the case flows of the account' do
      flow = flow_for('case_opened')
      flow_for('case_opened', {}, active: false)
      create(:crm_followup_flow, :active, trigger_type: 'case_opened')
      support_case = SupportCase.create!(conversation: conversation, title: 'Troca', details: 'Produto com defeito')

      listener.support_case_created(event('support_case.created', support_case: support_case, conversation: conversation))

      expect(CrmFollowupRun.pluck(:flow_id, :start_reason)).to eq([[flow.id, 'case_opened']])
    end

    it 'does not start the flow that opened the case' do
      flow = flow_for('case_opened')
      support_case = SupportCase.create!(conversation: conversation, title: 'Troca', details: 'Produto com defeito')

      listener.support_case_created(event('support_case.created', support_case: support_case, performed_by: flow))

      expect(CrmFollowupRun.count).to eq(0)
    end
  end

  describe 'lead_received' do
    it 'starts the flows for any source or the chosen one' do
      any_source = flow_for('lead_received')
      flow_for('lead_received').update_columns(trigger_config: { 'lead_source_id' => 999_999_999 }) # rubocop:disable Rails/SkipsModelValidations

      listener.crm_lead_received(event('crm.lead_received', conversation: conversation, lead_source: nil, account: account))

      expect(CrmFollowupRun.pluck(:flow_id)).to eq([any_source.id])
    end

    it 'starts the flow tied to the lead source that received the lead' do
      lead_source = create(:crm_lead_source, funnel: create(:crm_funnel, :with_stages, account: account))
      chosen = flow_for('lead_received', { 'lead_source_id' => lead_source.id })

      listener.crm_lead_received(event('crm.lead_received', conversation: conversation, lead_source: lead_source, account: account))

      expect(CrmFollowupRun.pluck(:flow_id)).to eq([chosen.id])
    end

    it 'ignores leads and cases that arrived before the flow was turned on' do
      lead_flow = flow_for('lead_received')
      case_flow = flow_for('case_opened')
      support_case = SupportCase.create!(conversation: conversation, title: 'Troca', details: 'Produto com defeito')
      before = 1.minute.ago

      lead_event = Events::Base.new('crm.lead_received', before, conversation: conversation, lead_source: nil, account: account)

      listener.crm_lead_received(lead_event)
      listener.support_case_created(Events::Base.new('support_case.created', before, support_case: support_case))

      expect(CrmFollowupRun.where(flow_id: [lead_flow.id, case_flow.id]).count).to eq(0)
    end

    it 'ignores test leads' do
      flow_for('lead_received')

      expect do
        listener.crm_lead_received(event('crm.lead_received', conversation: conversation, lead_source: nil, account: account, test: true))
      end.not_to change(CrmFollowupRun, :count)
    end
  end

  describe 'replies' do
    let(:flow) { flow_for('manual') }
    let!(:run) { create(:crm_followup_run, flow: flow, conversation: conversation, status: :waiting, wake_at: 1.day.from_now) }

    it 'hands customer messages to the runs of the conversation' do
      message = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming)

      listener.message_created(event('message.created', message: message))

      expect(Crm::Followups::ReplyJob).to have_been_enqueued.with(run.id, message.id)
    end

    it 'ignores our own messages and private notes' do
      outgoing = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing)
      note = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, private: true)

      listener.message_created(event('message.created', message: outgoing))
      listener.message_created(event('message.created', message: note))

      expect(Crm::Followups::ReplyJob).not_to have_been_enqueued
    end
  end

  describe 'conversation_resolved' do
    let(:flow) { flow_for('manual') }
    let!(:run) { create(:crm_followup_run, flow: flow, conversation: conversation, status: :waiting, wake_at: 1.day.from_now) }

    before { allow(Crm::Outbound).to receive(:cancel) }

    it 'cancels the active runs of the conversation' do
      listener.conversation_resolved(event('conversation.resolved', conversation: conversation))

      expect(run.reload).to have_attributes(status: 'cancelled', end_reason: 'conversation_resolved')
      expect(Crm::Outbound).to have_received(:cancel).with(source_type: 'followup', source_id: run.id)
    end

    it 'keeps the run of the flow that resolved the conversation' do
      listener.conversation_resolved(event('conversation.resolved', conversation: conversation, performed_by: flow))

      expect(run.reload.status).to eq('waiting')
    end
  end
end
