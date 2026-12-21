require 'rails_helper'

RSpec.describe CrmFollowupFlow do
  let(:account) { create(:account) }

  it 'is born switched off with a valid default tree' do
    flow = create(:crm_followup_flow, account: account)

    expect(flow).not_to be_active
    expect(flow.step_errors).to eq([])
  end

  it 'validates name and trigger' do
    create(:crm_followup_flow, account: account, name: 'Retomar contato')

    flow = build(:crm_followup_flow, account: account, name: ' retomar  CONTATO ', trigger_type: 'moon')

    expect(flow).not_to be_valid
    expect(flow.errors[:name]).to include(I18n.t('crm_followups.errors.name_taken'))
    expect(flow.errors[:trigger_type]).to include(I18n.t('crm_followups.errors.trigger_invalid'))
    expect(build(:crm_followup_flow, name: 'Retomar contato')).to be_valid
  end

  it 'validates silence settings with inboxes of the account' do
    inbox = create(:inbox, account: account)
    flow = build(:crm_followup_flow, account: account, trigger_type: 'silence', trigger_config: { 'silence_hours' => 0 })

    expect(flow).not_to be_valid
    flow.trigger_config = { 'silence_hours' => 24, 'inbox_ids' => [create(:inbox).id] }
    expect(flow).not_to be_valid
    expect(flow.errors[:trigger_config]).to include(I18n.t('crm_followups.errors.inboxes_invalid'))
    flow.trigger_config = { 'silence_hours' => 24, 'inbox_ids' => [inbox.id] }
    expect(flow).to be_valid
  end

  it 'requires a stage of the account for stage_entered' do
    funnel = create(:crm_funnel, :with_stages, account: account)
    other = create(:crm_funnel, :with_stages)
    flow = build(:crm_followup_flow, account: account, trigger_type: 'stage_entered',
                                     trigger_config: { 'funnel_id' => other.id, 'stage_id' => other.stages.first.id })

    expect(flow).not_to be_valid
    flow.trigger_config = { 'funnel_id' => funnel.id, 'stage_id' => funnel.stages.first.id }
    expect(flow).to be_valid
  end

  it 'accepts only lead sources of the account for lead_received' do
    mine = create(:crm_lead_source, account: account)
    other = create(:crm_lead_source)
    flow = build(:crm_followup_flow, account: account, trigger_type: 'lead_received', trigger_config: { 'lead_source_id' => other.id })

    expect(flow).not_to be_valid
    flow.trigger_config = { 'lead_source_id' => mine.id }
    expect(flow).to be_valid
    flow.trigger_config = {}
    expect(flow).to be_valid
  end

  describe 'resolving the conversation, which now belongs to macros' do
    let(:resolve) { { 'id' => 'a1', 'type' => 'action', 'kind' => 'resolve' } }
    let(:problem) { { step_id: 'a1', message: I18n.t('crm_followups.errors.steps.resolve_in_macros') } }

    def saved_with(steps)
      build(:crm_followup_flow, account: account, steps: steps).tap { |flow| flow.save!(validate: false) }
    end

    it 'is refused in a new flow, also inside a branch' do
      branch = { 'id' => 'c1', 'type' => 'condition', 'rule' => 'replied', 'yes' => [], 'no' => [resolve] }

      [[resolve], [branch]].each do |steps|
        flow = build(:crm_followup_flow, account: account, steps: steps)
        expect(flow).not_to be_valid
        expect(flow.step_errors).to eq([problem])
      end
    end

    it 'is refused when added to a saved flow' do
      flow = create(:crm_followup_flow, account: account)

      expect(flow.update(steps: flow.steps + [resolve])).to be(false)
      expect(flow.step_errors).to eq([problem])
    end

    it 'keeps working in a flow that already had it' do
      flow = saved_with([resolve])

      expect(flow.update(active: true)).to be(true)
      wait = { 'id' => 'w1', 'type' => 'wait', 'amount' => 1, 'unit' => 'days' }
      expect(flow.update(steps: [wait, resolve])).to be(true)
      expect(flow.update(steps: [wait, resolve, resolve.merge('id' => 'a2')])).to be(false)
      expect(flow.step_errors).to eq([problem.merge(step_id: 'a2')])
    end

    it 'does not come back once removed' do
      flow = saved_with([resolve])
      flow.update!(steps: [{ 'id' => 'e1', 'type' => 'end' }])

      expect(flow.update(steps: [resolve])).to be(false)
    end
  end

  it 'exposes step errors with step ids' do
    flow = build(:crm_followup_flow, account: account, steps: [{ 'id' => 'm', 'type' => 'send_message', 'content' => '' }])

    expect(flow).not_to be_valid
    expect(flow.step_errors).to eq([{ step_id: 'm', message: I18n.t('crm_followups.errors.steps.content_blank') }])
  end

  it 'cannot be switched on without steps' do
    flow = build(:crm_followup_flow, account: account, steps: [], active: true)

    expect(flow).not_to be_valid
    expect(flow.errors[:active]).to include(I18n.t('crm_followups.errors.steps_required_to_activate'))
  end

  it 'cancels active runs when switched off or deleted' do
    flow = create(:crm_followup_flow, :active, account: account)
    run = create(:crm_followup_run, flow: flow, status: :waiting, wake_at: 1.hour.from_now)
    allow(Crm::Outbound).to receive(:cancel)

    flow.update!(active: false)

    expect(run.reload).to have_attributes(status: 'cancelled', end_reason: 'flow_deactivated')
    expect(Crm::Outbound).to have_received(:cancel).with(source_type: 'followup', source_id: run.id)
  end

  it 'saves an old "open a case" step, also inside branches, as a handoff alert' do
    legacy = { 'id' => 'a1', 'type' => 'action', 'kind' => 'open_case', 'title' => 'Ligar' }
    steps = [{ 'id' => 'c1', 'type' => 'condition', 'rule' => 'replied', 'yes' => [], 'no' => [legacy.merge('id' => 'a2')] }, legacy]
    flow = create(:crm_followup_flow, account: account)
    flow.update_columns(steps: steps) # rubocop:disable Rails/SkipsModelValidations

    expect(flow.reload.legacy_case_step?).to be(true)
    flow.update!(name: 'Renomeado')

    expect(flow.reload.legacy_case_step?).to be(false)
    expect(flow.steps.last).to include('kind' => 'handoff_alert', 'title' => 'Ligar')
    expect(flow.steps.first['no'].first).to include('kind' => 'handoff_alert')
  end

  describe 'activation time' do
    let(:flow) { create(:crm_followup_flow) }

    it 'is set when the flow is turned on, cleared when turned off and renewed on the next activation' do
      expect(flow.activated_at).to be_nil

      freeze_time do
        flow.update!(active: true)
        expect(flow.activated_at).to eq(Time.current)
      end

      flow.update!(active: false)
      expect(flow.activated_at).to be_nil

      travel(1.day) do
        flow.update!(active: true)
        expect(flow.activated_at).to be_within(1.second).of(Time.current)
      end
    end

    it 'keeps the activation time when other fields change' do
      flow.update!(active: true)
      activated_at = flow.activated_at

      travel(1.hour) { flow.update!(name: 'Outro nome') }

      expect(flow.reload.activated_at).to be_within(1.second).of(activated_at)
    end

    it 'only enrolls events that happened after the activation' do
      flow.update!(active: true)

      expect(flow.enrolls_events_at?(1.minute.ago)).to be(false)
      expect(flow.enrolls_events_at?(1.minute.from_now)).to be(true)
      flow.update!(active: false)
      expect(flow.enrolls_events_at?(1.minute.from_now)).to be(false)
    end
  end
end
