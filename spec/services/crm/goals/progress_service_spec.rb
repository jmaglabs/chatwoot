require 'rails_helper'

RSpec.describe Crm::Goals::ProgressService do
  let(:account) { create(:account) }
  let(:seller) { create(:user, account: account, role: :agent, name: 'Ana Vendas') }
  let(:other_seller) { create(:user, account: account, role: :agent, name: 'Bruno Vendas') }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
  let(:won_stage) { funnel.stages.find_by(kind: :won) }
  let(:month) { Date.new(2026, 12, 1) }

  before do
    account.update!(reporting_timezone: 'America/Sao_Paulo')
    [seller, other_seller].each { |user| create(:crm_funnel_member, funnel: funnel, user: user) }
  end

  def won_card(assignee:, closed_at:, value_cents: nil, target_funnel: funnel)
    stage = target_funnel.stages.find_by(kind: :won)
    task = create(:crm_task, funnel: target_funnel, stage: stage, assignee: assignee, value_cents: value_cents)
    task.update_columns(closed_at: closed_at) # rubocop:disable Rails/SkipsModelValidations
    task
  end

  def progress(**)
    described_class.new(account: account, month: month, **).perform
  end

  it 'counts wins and value per seller and for the team, with the goals and percent' do
    won_card(assignee: seller, closed_at: Time.utc(2026, 12, 5, 12), value_cents: 150_000)
    won_card(assignee: seller, closed_at: Time.utc(2026, 12, 6, 12))
    won_card(assignee: other_seller, closed_at: Time.utc(2026, 12, 7, 12), value_cents: 50_000)
    create(:crm_goal, account: account, user: seller, metric: 'won_count', target: 4)
    create(:crm_goal, account: account, metric: 'won_value', target: 400_000)

    result = progress
    ana = result[:sellers].find { |row| row[:user][:id] == seller.id }

    expect(result[:sellers].map { |row| row[:user][:name] }).to eq(['Ana Vendas', 'Bruno Vendas'])
    expect(ana).to include(won_count: 2, won_value_cents: 150_000)
    expect(ana[:goals]['won_count']).to include(target: 4, percent: 50)
    expect(ana[:goals]['won_value']).to be_nil
    expect(result[:team]).to include(won_count: 3, won_value_cents: 200_000)
    expect(result[:team][:goals]['won_value']).to include(target: 400_000, percent: 50)
  end

  it 'uses the account timezone for the month boundaries' do
    # 2026-12-01 01:00 UTC is still November 30 in São Paulo (UTC-3).
    won_card(assignee: seller, closed_at: Time.utc(2026, 12, 1, 1))
    # 2027-01-01 02:00 UTC is still December 31 in São Paulo.
    won_card(assignee: seller, closed_at: Time.utc(2027, 1, 1, 2))

    expect(progress[:team][:won_count]).to eq(1)
    expect(progress[:timezone]).to eq('America/Sao_Paulo')
  end

  it 'stops counting a card that leaves the won stage' do
    task = won_card(assignee: seller, closed_at: Time.zone.local(2026, 12, 10))
    expect(progress[:team][:won_count]).to eq(1)

    task.update!(stage: funnel.stages.find_by(kind: :open))
    expect(progress[:team][:won_count]).to eq(0)
  end

  it 'counts a card without value as one win worth zero' do
    won_card(assignee: seller, closed_at: Time.utc(2026, 12, 10, 15), value_cents: nil)

    expect(progress[:team]).to include(won_count: 1, won_value_cents: 0)
  end

  it 'adds unassigned wins only to the team and filters by funnel' do
    other_funnel = create(:crm_funnel, :with_stages, account: account)
    won_card(assignee: nil, closed_at: Time.utc(2026, 12, 10, 15), value_cents: 1_000)
    won_card(assignee: seller, closed_at: Time.utc(2026, 12, 10, 15), target_funnel: other_funnel)

    expect(progress[:team][:won_count]).to eq(2)
    expect(progress(funnel: funnel)[:team]).to include(won_count: 1, won_value_cents: 1_000)
    expect(progress(funnel: funnel)[:sellers]).to be_empty
  end

  it 'shows only the viewer row when limited to one person' do
    won_card(assignee: other_seller, closed_at: Time.utc(2026, 12, 10, 15))

    result = progress(only_user: seller)
    expect(result[:sellers].map { |row| row[:user][:id] }).to eq([seller.id])
    expect(result[:sellers].first[:won_count]).to eq(0)
    expect(result[:team][:won_count]).to eq(1)
  end

  it 'counts only the given funnels when limited to them' do
    private_funnel = create(:crm_funnel, :with_stages, account: account)
    won_card(assignee: other_seller, closed_at: Time.utc(2026, 12, 10, 15), value_cents: 5_000)
    won_card(assignee: other_seller, closed_at: Time.utc(2026, 12, 10, 15), value_cents: 70_000, target_funnel: private_funnel)

    expect(progress[:team]).to include(won_count: 2, won_value_cents: 75_000)
    expect(progress(only_user: seller, funnel_ids: [funnel.id])[:team]).to include(won_count: 1, won_value_cents: 5_000)
    expect(progress(funnel_ids: [])[:team]).to include(won_count: 0, won_value_cents: 0)
  end

  it 'never counts cards of another account' do
    other_funnel = create(:crm_funnel, :with_stages, account: create(:account))
    won_card(assignee: nil, closed_at: Time.utc(2026, 12, 10, 15), target_funnel: other_funnel)

    expect(progress[:team][:won_count]).to eq(0)
  end
end
