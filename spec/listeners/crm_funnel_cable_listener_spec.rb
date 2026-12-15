require 'rails_helper'

describe CrmFunnelCableListener do
  let(:listener) { described_class.instance }
  let(:account) { create(:account) }
  let!(:admin) { create(:user, account: account, role: :administrator) }
  let!(:member) { create(:user, account: account, role: :agent) }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
  let!(:task) { create(:crm_task, funnel: funnel, stage: funnel.stages.first) }

  before do
    create(:user, account: account, role: :agent)
    create(:user, account: create(:account), role: :administrator)
    create(:crm_funnel_member, funnel: funnel, user: member)
    Current.user = nil
  end

  def expect_broadcast(event_name, task_payload)
    expect(ActionCableBroadcastJob).to receive(:perform_later).with(
      a_collection_containing_exactly(admin.pubsub_token, member.pubsub_token),
      event_name,
      { funnel_id: funnel.id, task: task_payload, account_id: account.id }
    )
  end

  it 'sends created cards to account admins and funnel members only' do
    expect_broadcast('crm.task_created', task.push_event_data)

    listener.crm_task_created(Events::Base.new('crm.task_created', Time.zone.now, task: task))
  end

  it 'sends updated cards to account admins and funnel members only' do
    expect_broadcast('crm.task_updated', task.push_event_data)

    listener.crm_task_updated(Events::Base.new('crm.task_updated', Time.zone.now, task: task))
  end

  it 'sends deleted cards to account admins and funnel members only' do
    task_data = { id: task.id, funnel_id: funnel.id, stage_id: task.stage_id }
    expect_broadcast('crm.task_deleted', task_data)

    listener.crm_task_deleted(Events::Base.new('crm.task_deleted', Time.zone.now, funnel_id: funnel.id, task_data: task_data))
  end

  it 'broadcasts card changes made through the API' do
    allow(ActionCableBroadcastJob).to receive(:perform_later)

    task.update!(title: 'Outro título')

    expect(ActionCableBroadcastJob).to have_received(:perform_later)
      .with(a_collection_containing_exactly(admin.pubsub_token, member.pubsub_token), 'crm.task_updated', hash_including(funnel_id: funnel.id))
  end
end
