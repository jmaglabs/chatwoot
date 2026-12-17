require 'rails_helper'

RSpec.describe Crm::Campaigns::ResumeJob do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }

  def campaign_with(status:, recipients: { 'pending' => 1 }, moved_at: 20.minutes.ago)
    campaign = create(:crm_campaign, account: account)
    campaign.update_columns(status: status) # rubocop:disable Rails/SkipsModelValidations
    recipients.each do |recipient_status, count|
      count.times do
        create(:crm_campaign_recipient, campaign: campaign, status: recipient_status,
                                        created_at: moved_at, updated_at: moved_at)
      end
    end
    campaign
  end

  before { clear_enqueued_jobs }

  it 'is scheduled every 10 minutes' do
    entry = YAML.load_file(Rails.root.join('config/schedule.yml'))['crm_campaigns_resume_job']

    expect(entry).to include('cron' => '*/10 * * * *', 'class' => described_class.name)
  end

  it 're-enqueues running campaigns with pending recipients and no progress for 15 minutes' do
    stale = campaign_with(status: 'running', recipients: { 'pending' => 2, 'queued' => 1 })

    expect { described_class.perform_now }
      .to have_enqueued_job(Crm::Campaigns::ProcessJob).with(stale.id).exactly(:once)
  end

  it 'leaves campaigns that moved recently, have nothing pending or are not running' do
    moving = campaign_with(status: 'running', recipients: { 'pending' => 1 })
    create(:crm_campaign_recipient, campaign: moving, status: 'queued', updated_at: 2.minutes.ago)
    campaign_with(status: 'running', recipients: { 'pending' => 1 }, moved_at: 5.minutes.ago)
    campaign_with(status: 'running', recipients: { 'queued' => 1, 'failed' => 1 })
    %w[draft cancelled finished].each { |status| campaign_with(status: status) }

    expect { described_class.perform_now }.not_to have_enqueued_job(Crm::Campaigns::ProcessJob)
  end

  it 'never handles a recipient twice when the resumed job overlaps a slow one' do
    funnel = create(:crm_funnel, :with_stages, account: account)
    admin = create(:user, account: account, role: :administrator)
    contact = create(:contact, account: account, name: 'Maria Teste')
    conversation = create(:conversation, account: account, contact: contact)
    create(:crm_task, funnel: funnel, account: account, conversation: conversation, contact: contact)
    campaign = create(:crm_campaign, account: account, audience: { funnel_id: funnel.id })
    Crm::Campaigns::Launcher.new(campaign, user: admin).start!
    campaign.recipients.update_all(updated_at: 20.minutes.ago) # rubocop:disable Rails/SkipsModelValidations
    clear_enqueued_jobs

    perform_enqueued_jobs(only: Crm::Campaigns::ProcessJob) { described_class.perform_now }
    Crm::Campaigns::ProcessJob.perform_now(campaign.id)

    expect(CrmOutboundMessage.where(source_type: CrmCampaign::OUTBOUND_SOURCE, source_id: campaign.id).count).to eq(1)
    expect(campaign.reload).to be_finished
    expect { described_class.perform_now }.not_to have_enqueued_job(Crm::Campaigns::ProcessJob)
  end
end
