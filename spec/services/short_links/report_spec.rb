require 'rails_helper'

RSpec.describe ShortLinks::Report do
  let(:account) { create(:account) }
  let(:summer) { create(:short_link, account: account, slug: 'summer', title: 'Summer sale', utm_campaign: 'summer') }
  let(:plain) { create(:short_link, account: account, slug: 'plain') }
  let(:foreign) { create(:short_link, slug: 'foreign', utm_campaign: 'summer') }
  # Tuesday, 12:00 in São Paulo.
  let(:now) { Time.utc(2031, 5, 20, 15) }

  around { |example| with_modified_env(SHORT_LINKS_DOMAIN: 'go.example.com') { example.run } }

  def click(link, at, device: 'mobile', host: nil)
    ShortLinkClick.create!(short_link_id: link.id, account_id: link.account_id, device: device, referrer_host: host, created_at: at)
  end

  def report(**params)
    travel_to(now) { described_class.new(account, ActionController::Parameters.new(params)).to_h }
  end

  before do
    click(summer, Time.utc(2031, 5, 20, 14), host: 'social.example')
    click(summer, Time.utc(2031, 5, 20, 2), host: 'social.example') # still the 19th in São Paulo
    click(plain, Time.utc(2031, 5, 19, 12), device: 'desktop')
    click(plain, Time.utc(2031, 5, 18, 3, 30), device: 'tablet', host: 'blog.example.org')
    click(plain, Time.utc(2031, 5, 18, 2), device: 'other', host: 'old.example') # the 17th in São Paulo
    click(foreign, Time.utc(2031, 5, 20, 14), host: 'foreign.example')
  end

  it 'counts the openings of the period, in the days of who reads it' do
    expect(report(days: 3, timezone: 'America/Sao_Paulo')).to eq(
      days: 3, since: Time.utc(2031, 5, 18, 3).to_i, until: now.to_i, total: 4,
      by_day: [{ date: '2031-05-18', clicks: 1 }, { date: '2031-05-19', clicks: 2 }, { date: '2031-05-20', clicks: 1 }],
      sources: [{ host: 'social.example', clicks: 2 }, { host: 'blog.example.org', clicks: 1 }, { host: nil, clicks: 1 }],
      devices: [{ device: 'mobile', clicks: 2 }, { device: 'desktop', clicks: 1 }, { device: 'tablet', clicks: 1 }, { device: 'other', clicks: 0 }],
      links: [{ id: summer.id, slug: 'summer', title: 'Summer sale', short_url: 'https://go.example.com/summer', clicks: 2 },
              { id: plain.id, slug: 'plain', title: nil, short_url: 'https://go.example.com/plain', clicks: 2 }],
      campaigns: [{ name: 'summer', clicks: 2 }]
    )
  end

  it 'uses UTC when the time zone is missing or unknown' do
    [{}, { timezone: 'Nowhere/Land' }].each do |zone|
      found = report(days: 3, **zone)

      expect(found).to include(since: Time.utc(2031, 5, 18).to_i, total: 5)
      expect(found[:by_day]).to eq([{ date: '2031-05-18', clicks: 2 }, { date: '2031-05-19', clicks: 1 }, { date: '2031-05-20', clicks: 2 }])
    end
  end

  it 'shows every day of the period, with zero where nobody opened' do
    found = report(days: 7, timezone: 'America/Sao_Paulo')

    expect(found[:by_day].pluck(:date)).to eq(%w[2031-05-14 2031-05-15 2031-05-16 2031-05-17 2031-05-18 2031-05-19 2031-05-20])
    expect(found[:by_day].pluck(:clicks)).to eq([0, 0, 0, 1, 1, 2, 1])
    expect(found[:total]).to eq(5)
  end

  it 'reads 30 days when the period is missing or makes no sense, and at most what is kept' do
    expect([nil, '', 'abc', 0, -5].map { |days| report(days: days)[:days] }).to all(eq(30))
    expect(report(days: '7')[:days]).to eq(7)
    expect(report(days: 100_000)).to include(days: 400, since: (now.beginning_of_day - 399.days).to_i)
  end

  it 'can be of one link only' do
    found = report(days: 3, timezone: 'America/Sao_Paulo', short_link_id: plain.id.to_s)

    expect(found).to include(total: 2, campaigns: [], sources: [{ host: 'blog.example.org', clicks: 1 }, { host: nil, clicks: 1 }])
    expect(found[:links].pluck(:slug)).to eq(['plain'])
    expect(found[:by_day].pluck(:clicks)).to eq([1, 1, 0])
  end

  it 'can be of one campaign only' do
    other = create(:short_link, account: account, slug: 'other', utm_campaign: 'summer')
    click(other, Time.utc(2031, 5, 20, 13), device: 'desktop')

    found = report(days: 3, timezone: 'America/Sao_Paulo', campaign: 'summer')

    expect(found).to include(total: 3, campaigns: [{ name: 'summer', clicks: 3 }])
    expect(found[:links].pluck(:slug)).to eq(%w[summer other])
    expect(report(days: 3, campaign: 'unknown')).to include(total: 0, links: [], sources: [], campaigns: [])
  end

  it 'never shows the links of another account, whatever is asked' do
    expect(report(days: 3, short_link_id: foreign.id)).to include(total: 0, links: [])
    travel_to(now) { expect(described_class.new(foreign.account, {}).to_h).to include(total: 1, links: [a_hash_including(slug: 'foreign')]) }
  end

  it 'shows the ten links, sources and campaigns with more openings' do
    links = Array.new(12) { |index| create(:short_link, account: account, utm_campaign: "campaign-#{index.to_s.rjust(2, '0')}") }
    links.each_with_index do |link, index|
      (index + 3).times { click(link, Time.utc(2031, 5, 20, 10), host: "site-#{index.to_s.rjust(2, '0')}.example") }
    end

    found = report(days: 1)

    expect(found[:links].pluck(:id)).to eq(links.last(10).reverse.map(&:id))
    expect(found[:links].pluck(:clicks)).to eq([14, 13, 12, 11, 10, 9, 8, 7, 6, 5])
    expect(found[:sources].size).to eq(10)
    expect(found[:sources].first).to eq(host: 'site-11.example', clicks: 14)
    expect(found[:campaigns].size).to eq(10)
    expect(found[:campaigns].first).to eq(name: 'campaign-11', clicks: 14)
  end

  it 'leaves out the openings of a deleted link at once, before they leave the table' do
    plain.destroy!

    expect(ShortLinkClick.where(short_link_id: plain.id).count).to eq(3)
    expect(report(days: 3, timezone: 'America/Sao_Paulo')).to include(
      total: 2, links: [a_hash_including(slug: 'summer')], sources: [{ host: 'social.example', clicks: 2 }],
      devices: [{ device: 'mobile', clicks: 2 }, { device: 'desktop', clicks: 0 }, { device: 'tablet', clicks: 0 }, { device: 'other', clicks: 0 }],
      by_day: [{ date: '2031-05-18', clicks: 0 }, { date: '2031-05-19', clicks: 1 }, { date: '2031-05-20', clicks: 1 }]
    )
    expect(report(days: 3, short_link_id: plain.id)).to include(total: 0, links: [])
  end

  it 'reads whatever comes in the place of the period, the link, the campaign and the time zone' do
    { { days: { a: 1 } } => 30, { days: %w[7 8] } => 30, { days: '9' * 40 } => 400, { timezone: { a: 1 } } => 30,
      { timezone: "UTC\u0000" } => 30 }.each do |params, days|
      expect(report(**params)).to include(days: days, total: 5), params.to_s
    end
    unread = [{ short_link_id: { a: 1 } }, { short_link_id: %w[x] }, { short_link_id: 'abc' }, { campaign: %w[summer] }, { campaign: { a: 1 } }]
    unread.each { |params| expect(report(days: 3, **params)).to include(total: 0, links: []), params.to_s }
    expect(report(days: 3, campaign: "sum\u0000mer")).to include(total: 2)
    expect(report(days: 3, short_link_id: "#{plain.id}\u0000")).to include(total: 3)
  end
end
