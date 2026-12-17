require 'rails_helper'

RSpec.describe Crm::Campaigns::Canceller do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
  let(:flow) { create(:crm_followup_flow, :active, account: account) }

  def card
    conversation = create(:conversation, account: account)
    create(:crm_task, funnel: funnel, account: account, conversation: conversation, contact: conversation.contact)
  end

  def started(campaign)
    Crm::Campaigns::Launcher.new(campaign, user: admin).start!
    campaign.reload
  end

  it 'cancels the pending recipients and the bubbles still waiting' do
    2.times { card }
    campaign = started(create(:crm_campaign, account: account, audience: { funnel_id: funnel.id }))
    Crm::Campaigns::Processor.new(campaign).process_batch(limit: 1)

    expect(described_class.new(campaign).cancel!).to be(true)

    expect(campaign.reload).to have_attributes(status: 'cancelled', finished_at: be_present)
    expect(campaign.recipients.order(:id).pluck(:status)).to eq(%w[queued cancelled])
    expect(campaign.outbound_messages.pluck(:status)).to eq(['cancelled'])
    expect(Crm::Campaigns::Progress.new([campaign]).counts(campaign)).to include('cancelled' => 2, 'pending' => 0, 'queued' => 0)
  end

  it 'cancels the follow-up runs the campaign started' do
    card
    campaign = started(create(:crm_campaign, :flow, account: account, followup_flow: flow, audience: { funnel_id: funnel.id }))
    Crm::Campaigns::Processor.new(campaign).process_batch
    run = campaign.recipients.first.followup_run
    expect(campaign.reload).to be_finished

    expect(described_class.new(campaign).cancel!).to be(true)

    expect(run.reload).to have_attributes(status: 'cancelled', end_reason: 'campaign_cancelled')
    expect(campaign.reload).to be_cancelled
  end

  it 'refuses drafts and campaigns with nothing left' do
    draft = create(:crm_campaign, account: account, audience: { funnel_id: funnel.id })
    expect(described_class.new(draft).cancel!).to be(false)
    expect(draft.reload).to be_draft

    card
    finished = started(create(:crm_campaign, account: account, audience: { funnel_id: funnel.id }))
    finished.recipients.update_all(status: 'skipped') # rubocop:disable Rails/SkipsModelValidations
    finished.update_columns(status: 'finished') # rubocop:disable Rails/SkipsModelValidations
    expect(described_class.new(finished).cancel!).to be(false)
  end

  it 'keeps a bubble of a cancelled campaign from going out even if it was still queued' do
    campaign = create(:crm_campaign, account: account, audience: { funnel_id: funnel.id })
    campaign.update_columns(status: 'cancelled') # rubocop:disable Rails/SkipsModelValidations
    row = create(:crm_outbound_message, conversation: create(:conversation, account: account), source_type: 'campaign',
                                        source_id: campaign.id, scheduled_at: Time.current)

    expect { Crm::OutboundDeliveryJob.perform_now(row.id) }.not_to change(Message, :count)
    expect(row.reload).to have_attributes(status: 'skipped', error_code: 'campaign_cancelled')
  end

  it 'keeps a bubble of a deleted campaign from going out' do
    row = create(:crm_outbound_message, conversation: create(:conversation, account: account), source_type: 'campaign',
                                        source_id: 0, scheduled_at: Time.current)

    expect { Crm::OutboundDeliveryJob.perform_now(row.id) }.not_to change(Message, :count)
    expect(row.reload).to have_attributes(status: 'skipped', error_code: 'campaign_cancelled')
  end
end
