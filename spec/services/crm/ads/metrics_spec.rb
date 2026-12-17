require 'rails_helper'

RSpec.describe Crm::Ads::Metrics do
  let(:account) { create(:account) }
  let(:ad) { CrmAd.create!(account: account, source_id: '9001', first_seen_at: 10.days.ago, last_seen_at: 1.day.ago) }
  let(:other_ad) { CrmAd.create!(account: account, source_id: '9002', first_seen_at: 1.day.ago, last_seen_at: 1.day.ago) }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account) }

  def click(target, at: 1.day.ago, contact: create(:contact, account: account), answered: false)
    conversation = create(:conversation, account: account, contact: contact,
                                         first_reply_created_at: (answered ? Time.current : nil))
    target.clicks.create!(account: account, conversation: conversation, contact: contact, clicked_at: at)
    contact
  end

  it 'counts clicks, people, answers, leads, deals and wins per ad' do
    lead = click(ad, answered: true)
    create(:crm_lead_mark, account: account, contact: lead)
    won_stage = funnel.stages.find_by(kind: :won)
    create(:crm_task, account: account, funnel: funnel, stage: won_stage, contact: lead)
    click(ad, contact: lead)
    click(ad)
    click(other_ad)

    result = described_class.new(account).by_ad([ad.id, other_ad.id])

    expect(result[ad.id]).to eq(clicks: 3, contacts: 2, answered: 1, leads: 1, deals: 1, won: 1)
    expect(result[other_ad.id]).to include(clicks: 1, contacts: 1, leads: 0)
  end

  it 'counts only the period asked, and sums the account' do
    click(ad, at: 40.days.ago)
    click(ad)
    click(other_ad)

    metrics = described_class.new(account, since: 30.days.ago)

    expect(metrics.by_ad([ad.id])[ad.id][:clicks]).to eq(1)
    expect(metrics.totals).to include(clicks: 2, contacts: 2)
    expect(described_class.new(account).totals[:clicks]).to eq(3)
  end

  it 'gives zeros to an ad without clicks and the last 30 days one by one' do
    click(ad, at: Time.current)

    metrics = described_class.new(account)
    daily = metrics.daily(ad, 'America/Sao_Paulo')

    expect(metrics.by_ad([other_ad.id])[other_ad.id]).to eq(described_class::FIELDS.index_with(0))
    expect(daily.size).to eq(30)
    expect(daily.sum { |day| day[:clicks] }).to eq(1)
  end
end
