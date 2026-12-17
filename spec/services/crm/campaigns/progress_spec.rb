require 'rails_helper'

RSpec.describe Crm::Campaigns::Progress do
  let(:account) { create(:account) }
  let(:campaign) { create(:crm_campaign, account: account) }

  def recipient(status, error_code: nil)
    create(:crm_campaign_recipient, campaign: campaign, status: status, error_code: error_code)
  end

  def bubble(recipient, status, error_code: nil, source_id: campaign.id)
    create(:crm_outbound_message, conversation: recipient.conversation, source_type: 'campaign', source_id: source_id,
                                  status: status, error_code: error_code)
  end

  it 'reads what happened to queued message recipients from the outbound queue' do
    sent = recipient('queued')
    2.times { bubble(sent, :sent) }
    waiting = recipient('queued')
    bubble(waiting, :sent)
    bubble(waiting, :queued)
    window = recipient('queued')
    bubble(window, :skipped, error_code: 'messaging_window_closed')
    failed = recipient('queued')
    bubble(failed, :failed, error_code: 'send_failed')
    cancelled = recipient('queued')
    bubble(cancelled, :cancelled)
    opted_out = recipient('skipped', error_code: 'contact_opted_out')
    bubble(opted_out, :skipped, error_code: 'contact_opted_out')
    recipient('pending')

    progress = described_class.new([campaign])

    expect(progress.counts(campaign)).to eq(
      'pending' => 1, 'queued' => 1, 'sent' => 1, 'enrolled' => 0, 'skipped' => 2, 'failed' => 1, 'cancelled' => 1
    )
    expect(progress.state(sent)).to eq(['sent', nil])
    expect(progress.state(waiting)).to eq(['queued', nil])
    expect(progress.state(window)).to eq(%w[skipped messaging_window_closed])
    expect(progress.state(failed)).to eq(%w[failed send_failed])
    expect(progress.state(opted_out)).to eq(%w[skipped contact_opted_out])
  end

  it 'ignores bubbles of other campaigns on the same conversation' do
    other = create(:crm_campaign, account: account)
    queued = recipient('queued')
    bubble(queued, :failed, error_code: 'send_failed', source_id: other.id)

    progress = described_class.new([campaign, other])

    expect(progress.state(queued)).to eq(['queued', nil])
    expect(progress.counts(campaign)).to include('queued' => 1, 'failed' => 0)
    expect(progress.counts(other).values.sum).to eq(0)
  end

  it 'keeps the stored status of flow recipients' do
    flow_campaign = create(:crm_campaign, :flow, account: account)
    enrolled = create(:crm_campaign_recipient, campaign: flow_campaign, status: 'enrolled')

    progress = described_class.new([flow_campaign])

    expect(progress.counts(flow_campaign)).to include('enrolled' => 1)
    expect(progress.state(enrolled)).to eq(['enrolled', nil])
  end
end
