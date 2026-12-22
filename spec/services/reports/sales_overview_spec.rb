require 'rails_helper'

RSpec.describe Reports::SalesOverview do
  let(:account) { create(:account) }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account, name: 'Vendas') }
  let(:new_stage) { funnel.stages.find_by(name: 'Novo') }
  let(:won_stage) { funnel.stages.find_by(kind: :won) }
  let(:lost_stage) { funnel.stages.find_by(kind: :lost) }
  let(:rule) { create(:crm_lead_rule, account: account, name: 'Anúncio do Instagram') }
  let(:lead_source) { create(:crm_lead_source, account: account, name: 'Formulário do site') }

  def overview(**)
    described_class.new(account: account, time_zone: 'America/Sao_Paulo', **).perform
  end

  def task(stage, contact: nil, created_at: 2.days.ago)
    record = travel_to(created_at) { create(:crm_task, account: account, funnel: funnel, stage: new_stage, contact: contact) }
    record.update!(stage: stage) unless stage == new_stage
    record
  end

  def lead(origin, marked_at: 1.day.ago, **attributes)
    create(:crm_lead_mark, account: account, origin: origin, marked_at: marked_at, **attributes).contact
  end

  it 'sums the cards of the funnels: created, open, won, lost and win rate' do
    task(new_stage)
    task(new_stage, created_at: 60.days.ago)
    task(won_stage)
    task(won_stage)
    task(lost_stage)
    other_account_funnel = create(:crm_funnel, :with_stages)
    create(:crm_task, account: other_account_funnel.account, funnel: other_account_funnel)

    totals = overview[:totals]

    expect(totals).to include(created: 4, open: 2, won: 2, lost: 1, win_rate: 66.7)
    expect(totals[:avg_time_to_win]).to be_within(60).of(2.days.to_i)
  end

  it 'lists each funnel with the cards of each stage right now' do
    task(new_stage)
    task(won_stage)

    row = overview[:funnels].sole

    expect(row).to include(id: funnel.id, name: 'Vendas', created: 2, open: 1, won: 1, lost: 0, win_rate: 100.0)
    expect(row[:stages].map { |stage| stage.slice(:name, :kind, :count) }).to eq(
      [{ name: 'Novo', kind: 'open', count: 1 }, { name: 'Em andamento', kind: 'open', count: 0 },
       { name: 'Ganho', kind: 'won', count: 1 }, { name: 'Perdido', kind: 'lost', count: 0 }]
    )
  end

  it 'counts the leads of the period by origin, rule and source, and how far they went' do
    won_lead = lead('rule', rule: rule)
    lead('rule', rule: rule)
    funnel_lead = lead('lead_source', lead_source: lead_source)
    lead('manual')
    lead('manual', marked_at: 40.days.ago)
    create(:crm_lead_mark, account: account, origin: 'manual', active: false, marked_at: 1.day.ago)
    task(won_stage, contact: won_lead)
    task(new_stage, contact: funnel_lead)

    leads = overview(days: 30)[:leads]

    expect(leads).to include(total: 4, with_deal: 2, won: 1, by_origin: { 'rule' => 2, 'manual' => 1, 'lead_source' => 1, 'prospector' => 0 })
    expect(leads[:by_rule]).to eq([{ id: rule.id, name: 'Anúncio do Instagram', count: 2 }])
    expect(leads[:by_source]).to eq([{ id: lead_source.id, name: 'Formulário do site', count: 1 }])
  end

  it 'counts who became a customer, by origin, and the next steps and value of the open leads' do
    customer = create(:crm_lead_mark, account: account, origin: 'prospector', marked_at: 1.day.ago)
    customer.change_status!('customer')
    lead('manual', next_step_at: 1.hour.ago, estimated_value_cents: 10_000, expected_close_on: Date.current + 10)
    lead('rule', rule: rule, next_step_at: 1.day.from_now, estimated_value_cents: 5_000, expected_close_on: Date.current + 90)
    lead('manual', marked_at: 60.days.ago, estimated_value_cents: 2_000)

    leads = overview(days: 30)[:leads]

    expect(leads).to include(customers: 1)
    expect(leads[:customers_by_origin]).to include('prospector' => 1, 'manual' => 0)
    expect(leads[:pipeline]).to eq(open: 3, overdue: 1, without_next_step: 1, estimated_cents: 17_000, closing_cents: 10_000)
  end

  it 'keeps the leads of a deleted rule without a name' do
    lead('rule', rule_id: nil, origin_name: 'Regra antiga')

    expect(overview[:leads][:by_rule]).to eq([{ id: nil, name: nil, count: 1 }])
  end

  it 'summarizes the ads only when the account has clicks' do
    expect(overview[:ads]).to be_nil

    ad = CrmAd.create!(account: account, source_id: '9001', first_seen_at: 2.days.ago, last_seen_at: 1.day.ago)
    contact = create(:contact, account: account)
    ad.clicks.create!(account: account, contact: contact, clicked_at: 1.day.ago)
    create(:crm_lead_mark, account: account, contact: contact)

    expect(overview[:ads]).to include(ads: 1, clicks: 1, contacts: 1, leads: 1, deals: 0, won: 0)
  end

  it 'gives the spend of the ads only when the money was asked for' do
    create(:crm_ad_spend, ad_account: create(:crm_ad_account, account: account), spend: 50,
                          date: Time.current.in_time_zone('America/Sao_Paulo').to_date)

    expect(overview[:ad_spend]).to eq([])
    expect(overview(with_money: true)[:ad_spend]).to eq([{ spend: 50.0, revenue: 0.0, return: 0.0, sales: 0, currency: 'BRL' }])
  end

  it 'gives leads, created and won cards per day of the period' do
    lead('manual', marked_at: Time.current)
    task(won_stage, created_at: Time.current)

    daily = overview(days: 7)[:daily]

    expect(daily.size).to eq(7)
    expect(daily.last).to include(leads: 1, created: 1, won: 1)
  end

  it 'falls back to 30 days for an unknown period' do
    expect(overview(days: '5')[:days]).to eq(30)
  end
end
