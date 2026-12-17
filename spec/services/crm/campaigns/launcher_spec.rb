require 'rails_helper'

RSpec.describe Crm::Campaigns::Launcher do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
  let(:campaign) { create(:crm_campaign, account: account, audience: { funnel_id: funnel.id }) }

  def card
    conversation = create(:conversation, account: account)
    create(:crm_task, funnel: funnel, account: account, conversation: conversation, contact: conversation.contact)
  end

  def refusal_key(campaign)
    described_class.new(campaign, user: admin).start!
    nil
  rescue described_class::Refused => e
    e.key
  end

  it 'writes one pending recipient per card, starts the campaign and enqueues the processing' do
    cards = [card, card]

    expect { described_class.new(campaign, user: admin).start! }
      .to have_enqueued_job(Crm::Campaigns::ProcessJob).with(campaign.id).on_queue('low')

    expect(campaign.reload).to have_attributes(status: 'running', started_by: admin, recipients_count: 2)
    expect(campaign.started_at).to be_present
    expect(campaign.recipients.pluck(:crm_task_id, :conversation_id, :status))
      .to match_array(cards.map { |task| [task.id, task.conversation_id, 'pending'] })
  end

  it 'refuses to start twice' do
    card
    described_class.new(campaign, user: admin).start!

    expect(refusal_key(campaign)).to eq('not_draft')
    expect(campaign.recipients.count).to eq(1)
  end

  it 'refuses an empty audience' do
    expect { described_class.new(campaign, user: admin).start! }
      .to raise_error(described_class::Refused, I18n.t('crm_campaigns.errors.audience_empty'))
    expect(campaign.reload).to be_draft
  end

  it 'refuses an audience over the limit, creating nothing' do
    stub_const('Crm::Campaigns::Audience::MAX_RECIPIENTS', 2)
    3.times { card }

    expect(refusal_key(campaign)).to eq('audience_too_large')
    expect(campaign.reload).to be_draft
    expect(CrmCampaignRecipient.count).to eq(0)
    expect(Crm::Campaigns::ProcessJob).not_to have_been_enqueued
  end

  it 'refuses while the account is paused' do
    card
    create(:crm_send_setting, account: account, paused: true)

    expect(refusal_key(campaign)).to eq('account_paused')
  end

  it 'refuses a flow that is off or has no steps' do
    card
    flow = create(:crm_followup_flow, account: account, active: false)
    flow_campaign = create(:crm_campaign, :flow, account: account, followup_flow: flow, audience: { funnel_id: funnel.id })

    expect(refusal_key(flow_campaign)).to eq('flow_inactive')

    flow.update_columns(active: true, steps: []) # rubocop:disable Rails/SkipsModelValidations
    expect(refusal_key(flow_campaign.reload)).to eq('flow_inactive')
  end
end
