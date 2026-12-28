require 'rails_helper'

RSpec.describe CrmFollowupFlow do
  let(:account) { create(:account) }

  it 'is born switched off with a valid default list of steps' do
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
    expect(flow.graph.find('a1')).to include('kind' => 'handoff_alert', 'title' => 'Ligar')
    expect(flow.graph.find('a2')).to include('kind' => 'handoff_alert', 'next' => 'a1')
  end

  describe 'steps saved as a tree before the board' do
    let(:tree) do
      [{ 'id' => 'c1', 'type' => 'condition', 'rule' => 'replied', 'yes' => [], 'no' => [{ 'id' => 'e1', 'type' => 'end' }] },
       { 'id' => 'm1', 'type' => 'send_message', 'content' => 'Oi' }]
    end
    let(:flow) { create(:crm_followup_flow, account: account).tap { |flow| flow.update_columns(steps: tree) } } # rubocop:disable Rails/SkipsModelValidations

    it 'reads as linked steps and stays as it is until the steps change' do
      flow.update!(active: true)

      expect(flow.reload.steps).to eq(tree)
      expect(flow.graph.branch_entry('c1', 'yes')).to eq('m1')

      flow.update!(steps: tree.last(1))
      expect(flow.reload.steps).to eq('start' => 'm1', 'blocks' => [tree.last.merge('next' => nil)])
    end
  end

  describe 'steps not linked to the start' do
    let(:steps) do
      { 'start' => 'm1', 'blocks' => [{ 'id' => 'm1', 'type' => 'send_message', 'content' => 'Oi', 'next' => nil },
                                      { 'id' => 'm2', 'type' => 'send_message', 'content' => 'Oi de novo', 'next' => nil }] }
    end
    let(:not_linked) { { step_id: 'm2', message: I18n.t('crm_followups.errors.steps.not_linked') } }

    it 'can be saved while the flow is off and refuse to turn it on' do
      flow = create(:crm_followup_flow, account: account, steps: steps)

      expect(flow.update(active: true)).to be(false)
      expect(flow.step_errors).to eq([not_linked])
    end

    it 'never keep a flow from being turned off' do
      flow = create(:crm_followup_flow, :active, account: account)
      flow.update_columns(steps: steps) # rubocop:disable Rails/SkipsModelValidations

      expect(flow.update(name: 'Outro nome')).to be(false)
      expect(flow.update(active: false)).to be(true)
    end

    it 'do not count as steps to run when nothing is linked' do
      flow = build(:crm_followup_flow, account: account, active: true, steps: steps.merge('start' => nil))

      expect(flow).not_to be_valid
      expect(flow.errors[:active]).to include(I18n.t('crm_followups.errors.steps_required_to_activate'))
      expect(Crm::Followups::Starter.start(flow: flow, conversation: create(:conversation, account: account), reason: 'manual')).to be_nil
    end
  end

  describe 'using a stage that no longer exists' do
    let(:gone) { { 'funnel_id' => 0, 'stage_id' => 0 } }
    let(:steps) { [{ 'id' => 'a1', 'type' => 'action', 'kind' => 'move_stage' }.merge(gone)] }
    let(:flow) { create(:crm_followup_flow, :active, account: account) }

    before { flow.update_columns(steps: steps, trigger_type: 'stage_entered', trigger_config: gone) } # rubocop:disable Rails/SkipsModelValidations

    it 'is turned off, with its runs cancelled' do
      run = create(:crm_followup_run, flow: flow, status: :waiting, wake_at: 1.hour.from_now)

      expect(flow.update(active: false)).to be(true)
      expect(flow.reload).to have_attributes(active: false, activated_at: nil, steps: steps)
      expect(run.reload).to have_attributes(status: 'cancelled', end_reason: 'flow_deactivated')
    end

    it 'is turned off even with an old "open a case" step' do
      legacy = steps + [{ 'id' => 'a2', 'type' => 'action', 'kind' => 'open_case', 'title' => 'Ligar' }]
      flow.update_columns(steps: legacy) # rubocop:disable Rails/SkipsModelValidations

      expect(flow.reload.update(active: false)).to be(true)
    end

    it 'cannot be changed or turned on again without a fix' do
      expect(flow.update(active: false, description: 'Outra')).to be(false)
      flow.reload.update!(active: false)

      expect(flow.update(active: true)).to be(false)
      expect(flow.errors.attribute_names).to include(:steps, :trigger_config)
    end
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
