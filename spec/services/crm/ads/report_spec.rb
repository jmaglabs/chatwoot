require 'rails_helper'

# Made-up account, ads and people: nothing here calls Meta.
RSpec.describe Crm::Ads::Report do
  let(:account) { create(:account, reporting_timezone: 'America/Sao_Paulo') }
  let(:ad_account) { create(:crm_ad_account, account: account, name: 'Conta A', last_synced_at: Time.zone.parse('2026-12-18T10:00:00Z')) }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
  let(:won_stage) { funnel.stages.find_by(kind: :won) }
  let(:open_stage) { funnel.stages.find_by(name: 'Novo') }
  let(:person) { create(:contact, account: account) }

  before { travel_to Time.zone.parse('2026-12-18T15:00:00Z') }

  def report(days: nil, from: nil, to: nil, **)
    described_class.new(account: account, period: Crm::Ads::ReportPeriod.new(account, days: days, from: from, to: to), **)
  end

  def spend(ad_id, amount, date: Date.new(2026, 12, 17), **)
    create(:crm_ad_spend, ad_account: ad_account, external_ad_id: ad_id, spend: amount, date: date, **)
  end

  def click(ad_id, contact: person, at: 2.days.ago)
    ad = CrmAd.find_or_create_by!(account: account, source_id: ad_id) do |item|
      item.assign_attributes(headline: "Anúncio #{ad_id}", first_seen_at: at, last_seen_at: at)
    end
    ad.clicks.create!(account: account, contact: contact, clicked_at: at)
  end

  def sale(value_cents, contact: person, at: 1.day.ago, currency: 'BRL')
    travel_to(at) do
      create(:crm_task, account: account, funnel: funnel, stage: won_stage, contact: contact, value_cents: value_cents, currency: currency)
    end
  end

  it 'puts spend, conversations, leads and sales together, with the costs and the return' do
    spend('101', 60, impressions: 1000, clicks: 40)
    spend('101', 40, date: Date.new(2026, 12, 10))
    2.times { click('101') }
    click('101', contact: create(:crm_lead_mark, account: account).contact)
    sale(30_000)

    result = report.perform

    expect(result).to include(from: '2026-11-19', to: '2026-12-18', currency: 'BRL', currencies: ['BRL'], unlinked: nil)
    expect(result[:totals]).to eq(
      spend: 100.0, impressions: 1000, clicks: 40, conversations: 3, leads: 1, sales: 1, sales_without_value: 0, sales_other_currency: 0,
      revenue: 300.0, return: 3.0, cost_per_conversation: 33.33, cost_per_lead: 100.0, cost_per_sale: 100.0
    )
  end

  it 'groups by campaign and ad set, with the latest names, and keeps ads that only spent' do
    spend('101', 10, date: Date.new(2026, 12, 1), campaign_name: 'Nome antigo')
    spend('101', 10, campaign_name: 'Nome novo', ad_name: 'Vídeo')
    spend('102', 5, external_adset_id: '8002', adset_name: 'Outro conjunto')
    spend('103', 90, external_campaign_id: '7002', campaign_name: 'Só gasto')
    click('101')

    campaigns = report.perform[:campaigns]

    expect(campaigns.pluck(:name, :spend, :conversations)).to eq([['Só gasto', 90.0, 0], ['Nome novo', 25.0, 1]])
    expect(campaigns.first).to include(cost_per_conversation: nil, return: 0.0)
    expect(campaigns.last[:adsets].pluck(:name, :spend)).to eq([['Conjunto de teste', 20.0], ['Outro conjunto', 5.0]])
    expect(campaigns.last[:adsets].first[:ads].sole).to include(id: '101', name: 'Vídeo', crm_ad_id: CrmAd.sole.id)
  end

  it 'counts a person once per level, even with two ads of the same campaign' do
    create(:crm_lead_mark, account: account, contact: person)
    %w[101 102].each do |id|
      spend(id, 10)
      click(id)
    end

    campaign = report.perform[:campaigns].sole

    expect(campaign).to include(leads: 1, conversations: 2)
    expect(campaign[:adsets].sole[:ads].pluck(:leads)).to eq([1, 1])
  end

  describe 'the ad a sale counts for' do
    before { %w[101 102].each { |id| spend(id, 10) } }

    def sales_by_ad
      report.perform[:campaigns].sole[:adsets].sole[:ads].to_h { |ad| [ad[:id], ad[:sales]] }
    end

    it 'is the last one clicked before it, only once' do
      click('101', at: 5.days.ago)
      click('102', at: 3.days.ago)
      click('101', at: 1.hour.ago)
      sale(10_000)

      expect(sales_by_ad).to eq('101' => 0, '102' => 1)
    end

    it 'goes back 90 days and no more' do
      click('101', at: 90.days.ago)
      sale(10_000)
      late = create(:contact, account: account)
      click('102', contact: late, at: 92.days.ago)
      sale(10_000, contact: late)

      expect(sales_by_ad).to eq('101' => 1, '102' => 0)
    end

    it 'is none when the sale was undone' do
      click('101')
      sale(10_000).update!(stage: open_stage)

      expect(report.perform[:totals]).to include(sales: 0, revenue: 0.0)
    end
  end

  it 'counts sales without value or in another currency and leaves them out of the return' do
    spend('101', 100)
    click('101')
    sale(nil)
    sale(50_000, currency: 'USD')
    sale(20_000)

    expect(report.perform[:totals]).to include(sales: 3, sales_without_value: 1, sales_other_currency: 1, revenue: 200.0, return: 2.0)
  end

  it 'never mixes currencies and can be asked for one ad account' do
    dollars = create(:crm_ad_account, account: account, name: 'Conta B', currency: 'USD', time_zone: 'America/Los_Angeles')
    spend('101', 100)
    create(:crm_ad_spend, ad_account: dollars, external_ad_id: '201', spend: 30, date: Date.new(2026, 12, 17))

    result = report.perform
    expect(result).to include(currency: 'BRL', currencies: %w[BRL USD])
    expect(result[:totals][:spend]).to eq(100.0)
    expect(result[:ad_accounts].pluck(:name, :time_zone_differs)).to eq([['Conta A', false], ['Conta B', true]])
    expect(report(currency: 'usd').perform[:totals][:spend]).to eq(30.0)
    expect(report(ad_account_id: dollars.id).perform).to include(currency: 'USD', totals: include(spend: 30.0))
  end

  describe 'with Meta and Google together' do
    let(:google) { create(:crm_ad_account, account: account, platform: 'google', name: 'Conta G') }

    before do
      spend('101', 100)
      create(:crm_ad_spend, ad_account: google, external_ad_id: '301', external_campaign_id: '7301', spend: 40, date: Date.new(2026, 12, 17))
      click('999')
      click('888').ad.update!(platform: 'google')
    end

    it 'adds both and can be asked for one platform' do
      both = report.perform
      expect(both).to include(platform: nil, platforms: %w[meta google], totals: include(spend: 140.0))
      expect(both[:campaigns].pluck(:platform)).to eq(%w[meta google])
      expect(both[:unlinked][:ads].pluck(:id)).to contain_exactly('888', '999')

      only_google = report(platform: 'google').perform
      expect(only_google).to include(platform: 'google', platforms: %w[meta google], totals: include(spend: 40.0))
      expect(only_google[:ad_accounts].pluck(:name)).to eq(['Conta G'])
      expect(only_google[:unlinked][:ads].pluck(:id)).to eq(['888'])
      expect(only_google[:daily].sum { |day| day[:spend] }).to eq(40.0)
    end

    it 'ignores an ad account of another platform and a platform that does not exist' do
      only_meta = report(platform: 'meta', ad_account_id: google.id).perform
      expect(only_meta).to include(ad_account_id: nil, totals: include(spend: 100.0))
      expect(only_meta[:unlinked][:ads].pluck(:id)).to eq(['999'])
      expect(report(platform: 'x').perform).to include(platform: nil)
    end

    it 'shows a campaign Google gives only as a whole, without ad sets' do
      create(:crm_ad_spend, ad_account: google, external_ad_id: 'campaign-7400', external_campaign_id: '7400', campaign_name: 'Máximo',
                            external_adset_id: nil, adset_name: nil, spend: 500, date: Date.new(2026, 12, 17))
      click('campaign-7400')

      expect(report.perform[:campaigns].first).to include(name: 'Máximo', spend: 500.0, conversations: 1, adsets: [],
                                                          crm_ad_id: CrmAd.find_by(source_id: 'campaign-7400').id)
    end
  end

  it 'reads an ad account without currency in the default one' do
    spend('101', 100)
    ad_account.update!(currency: nil)

    expect(report.perform).to include(currency: 'BRL', currencies: ['BRL'], totals: include(spend: 100.0), ad_accounts: [include(currency: 'BRL')])
    expect(described_class.money_summaries(account, days: 30)).to contain_exactly(include(currency: 'BRL', spend: 100.0))
  end

  it 'keeps ads of no chosen account apart from the totals' do
    spend('101', 10)
    click('999')
    sale(10_000)

    result = report.perform

    expect(result[:totals]).to include(conversations: 0, sales: 0)
    expect(result[:unlinked]).to include(conversations: 1, sales: 1, revenue: 100.0, ads: [include(id: '999', name: 'Anúncio 999')])
    expect(report(ad_account_id: ad_account.id).perform[:unlinked]).to be_nil
  end

  it 'keeps the campaign of an ad that stopped spending before the period' do
    spend('101', 10, date: Date.new(2026, 10, 1))
    click('101')

    expect(report(days: 7).perform[:campaigns].sole).to include(name: 'Campanha de teste', spend: 0.0, conversations: 1, return: nil)
  end

  it 'counts for the campaign a tracked link that has no spend of its own ad' do
    google = create(:crm_ad_account, account: account, platform: 'google', name: 'Conta G')
    create(:crm_ad_spend, ad_account: google, external_ad_id: '600100', spend: 10, date: Date.new(2026, 12, 17))
    click('campaign-7001')
    click('600999')
    CrmAd.where(account: account).find_each { |ad| ad.update!(external_campaign_id: '7001', platform: 'google') }

    result = report.perform

    expect(result[:unlinked]).to be_nil
    expect(result[:totals]).to include(spend: 10.0, conversations: 2)
    campaign = result[:campaigns].sole
    expect(campaign).to include(id: '7001', name: 'Campanha de teste', conversations: 2)
    expect(campaign[:adsets].flat_map { |adset| adset[:ads] }.pluck(:id)).to eq(['600100'])
  end

  it 'gives every day of the period, in the time zone of the account' do
    spend('101', 10)
    click('101', at: 10.days.ago)
    sale(10_000, at: Time.zone.parse('2026-12-17T01:30:00Z')) # still the 16th in São Paulo

    daily = report(days: 7).perform[:daily]

    expect(daily.size).to eq(7)
    expect(daily.find { |day| day[:date] == '2026-12-16' }).to include(sales: 1, revenue: 100.0, spend: 0.0)
    expect(daily.find { |day| day[:date] == '2026-12-17' }).to include(sales: 0, spend: 10.0)
  end

  it 'takes two dates in any order, up to a year' do
    spend('101', 10)

    expect(report(from: '2026-12-17', to: '2026-12-01').perform).to include(from: '2026-12-01', to: '2026-12-17')
    expect(report(from: '2020-01-01', to: '2026-12-17').perform).to include(from: '2025-12-17', to: '2026-12-17')
    expect(report(from: 'x', to: '2026-12-17', days: 5).perform).to include(from: '2026-11-19', to: '2026-12-18')
  end

  it 'reads nothing from other accounts' do
    spend('101', 10)
    other = create(:crm_ad_account)
    create(:crm_ad_spend, ad_account: other, external_ad_id: '101', spend: 500, date: Date.new(2026, 12, 17))

    expect(report.perform[:totals][:spend]).to eq(10.0)
    expect(report(ad_account_id: other.id).perform).to include(ad_account_id: nil, totals: include(spend: 10.0))
    expect(described_class.new(account: create(:account)).perform).to include(ad_accounts: [], campaigns: [], unlinked: nil)
  end
end
