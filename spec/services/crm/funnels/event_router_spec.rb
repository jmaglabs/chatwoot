require 'rails_helper'

RSpec.describe Crm::Funnels::EventRouter do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
  let(:new_stage) { funnel.stages.first }
  let(:working_stage) { funnel.stages.second }
  let(:won_stage) { funnel.won_stage }
  let!(:task) { create(:crm_task, funnel: funnel, stage: new_stage, conversation: conversation) }

  def route(event, **args)
    described_class.call(event: event, **args)
  end

  it 'moves the cards of the conversation to the chosen stage, at the top' do
    other_task = create(:crm_task, funnel: funnel, stage: working_stage)
    funnel.update!(event_routes: { 'customer_replied' => working_stage.id })

    moved = route(:customer_replied, conversation: conversation)

    expect(moved).to eq([task])
    expect(task.reload).to have_attributes(stage_id: working_stage.id, position: 0)
    expect(other_task.reload.position).to eq(1)
  end

  it 'records the move in the history without a user' do
    agent = create(:user, account: account)
    Current.user = agent
    funnel.update!(event_routes: { 'customer_replied' => working_stage.id })

    route('customer_replied', conversation: conversation)

    change = task.stage_changes.last
    expect(change).to have_attributes(from_stage_id: new_stage.id, to_stage_id: working_stage.id, user_id: nil)
    expect(Current.user).to eq(agent)
  ensure
    Current.reset
  end

  it 'sends the funnel as the author of the change and restores the context' do
    funnel.update!(event_routes: { 'customer_replied' => working_stage.id })
    allow(Rails.configuration.dispatcher).to receive(:dispatch)

    route(:customer_replied, conversation: conversation)

    expect(Rails.configuration.dispatcher).to have_received(:dispatch)
      .with(Events::Types::CRM_TASK_STAGE_CHANGED, anything, hash_including(performed_by: funnel))
    expect(Current.executed_by).to be_nil
  end

  it 'routes only the given card' do
    funnel.update!(event_routes: { 'lead_received' => working_stage.id })
    second_funnel = create(:crm_funnel, :with_stages, account: account)
    second_funnel.update!(event_routes: { 'lead_received' => second_funnel.stages.second.id })
    other_task = create(:crm_task, funnel: second_funnel, stage: second_funnel.stages.first, conversation: conversation)

    route(:lead_received, task: task)

    expect(task.reload.stage).to eq(working_stage)
    expect(other_task.reload.stage).to eq(second_funnel.stages.first)
  end

  it 'uses the route of each funnel and ignores funnels without one' do
    routed = create(:crm_funnel, :with_stages, account: account)
    routed.update!(event_routes: { 'case_opened' => routed.stages.second.id })
    routed_task = create(:crm_task, funnel: routed, stage: routed.stages.first, conversation: conversation)

    route(:case_opened, conversation: conversation)

    expect(routed_task.reload.stage).to eq(routed.stages.second)
    expect(task.reload.stage).to eq(new_stage)
  end

  it 'is idempotent' do
    funnel.update!(event_routes: { 'customer_replied' => working_stage.id })

    route(:customer_replied, conversation: conversation)

    expect { expect(route(:customer_replied, conversation: conversation)).to eq([]) }
      .not_to change(CrmTaskStageChange, :count)
  end

  it 'does not move closed cards' do
    task.place!(won_stage, 0)
    funnel.update!(event_routes: { 'customer_replied' => working_stage.id, 'conversation_resolved' => new_stage.id })

    route(:customer_replied, conversation: conversation)
    route(:conversation_resolved, conversation: conversation)

    expect(task.reload.stage).to eq(won_stage)
  end

  it 'reopens closed cards on conversation_reopened' do
    task.place!(won_stage, 0)
    funnel.update!(event_routes: { 'conversation_reopened' => working_stage.id })

    route(:conversation_reopened, conversation: conversation)

    expect(task.reload).to have_attributes(stage_id: working_stage.id, closed_at: nil)
  end

  it 'moves open cards to a closing stage' do
    funnel.update!(event_routes: { 'conversation_resolved' => won_stage.id })

    route(:conversation_resolved, conversation: conversation)

    expect(task.reload.closed_at).to be_present
  end

  it 'ignores unknown events, missing records and empty routes' do
    funnel.update!(event_routes: { 'customer_replied' => working_stage.id })

    expect(route(:message_deleted, conversation: conversation)).to eq([])
    expect(route(:customer_replied)).to eq([])
    expect(route(:case_opened, conversation: conversation)).to eq([])
    expect(task.reload.stage).to eq(new_stage)
  end

  it 'keeps accounts apart' do
    other_account = create(:account)
    other_funnel = create(:crm_funnel, :with_stages, account: other_account)
    other_funnel.update!(event_routes: { 'customer_replied' => other_funnel.stages.second.id })
    other_task = create(:crm_task, funnel: other_funnel, stage: other_funnel.stages.first)
    # A stale route can never point outside the funnel or the account.
    funnel.update_column(:event_routes, { 'customer_replied' => other_funnel.stages.second.id }) # rubocop:disable Rails/SkipsModelValidations

    route(:customer_replied, conversation: conversation)
    route(:customer_replied, task: other_task.tap { |item| item.account_id = account.id })

    expect(task.reload.stage).to eq(new_stage)
    expect(other_task.reload.stage).to eq(other_funnel.stages.first)
  end

  it 'logs and skips failures instead of raising' do
    funnel.update!(event_routes: { 'customer_replied' => working_stage.id })
    allow_any_instance_of(CrmTask).to receive(:place!).and_raise(ActiveRecord::RecordInvalid) # rubocop:disable RSpec/AnyInstance
    allow(Rails.logger).to receive(:warn)

    expect(route(:customer_replied, conversation: conversation)).to eq([])
    expect(Rails.logger).to have_received(:warn).with(/customer_replied skipped for task #{task.id}/)
  end

  it 'never raises when the lookup itself fails' do
    allow(CrmTask).to receive(:where).and_raise(ActiveRecord::ConnectionNotEstablished)
    allow(Rails.logger).to receive(:warn)

    expect(route(:customer_replied, conversation: conversation)).to eq([])
  end
end
