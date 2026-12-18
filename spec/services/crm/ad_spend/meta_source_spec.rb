require 'rails_helper'

RSpec.describe Crm::AdSpend::MetaSource, :meta_ads do
  subject(:source) { described_class.new(connection) }

  let(:connection) { create(:crm_meta_connection, :configured) }
  let(:insights) { "#{MetaAdsHelpers::GRAPH}/act_900/insights" }
  let(:day) { Date.new(2026, 12, 18) }

  def having_reason(reason)
    an_object_having_attributes(class: Crm::AdSpend::Error, reason: reason)
  end

  def rows
    found = []
    source.each_spend_page('900', day - 7, day) { |page| found.concat(page) }
    found
  end

  it 'reads every page by the cursor, with the token only in the header' do
    stub_request(:get, insights).with(query: hash_including({})).to_return(body: meta_ads_body([meta_ads_row], after: 'CURSOR2'))
    stub_request(:get, insights).with(query: hash_including('after' => 'CURSOR2')).to_return(body: meta_ads_body([meta_ads_row(ad_id: '6002')]))

    expect(rows.pluck(:external_ad_id)).to eq(%w[6001 6002])
    expect(a_request(:get, insights).with(query: hash_including('level' => 'ad', 'time_increment' => '1',
                                                                'time_range' => '{"since":"2026-12-11","until":"2026-12-18"}'),
                                          headers: { 'Authorization' => 'Bearer EAAtesttoken123' })).to have_been_made.twice
    expect(a_request(:get, /access_token|EAAtesttoken123/)).not_to have_been_made
  end

  it 'turns a row into numbers and keeps the names' do
    stub_request(:get, insights).with(query: hash_including({})).to_return(body: meta_ads_body([meta_ads_row, meta_ads_row(ad_id: nil)]))

    expect(rows).to eq([{ date: day, external_ad_id: '6001', ad_name: 'Anúncio', external_adset_id: '8001', adset_name: 'Conjunto',
                          external_campaign_id: '7001', campaign_name: 'Campanha', spend: BigDecimal('12.34'), impressions: 100, clicks: 5,
                          currency: 'BRL' }])
  end

  it 'asks also for archived and deleted ads, and goes on without the filter when Meta refuses it' do
    stub_request(:get, insights).with(query: hash_including({})).to_return do |request|
      next { status: 400, body: meta_ads_error(100) } if request.uri.query_values['filtering']

      { body: meta_ads_body([meta_ads_row]) }
    end

    expect(rows.size).to eq(1)
    expect(a_request(:get, insights).with(query: hash_including('filtering' => /DELETED/))).to have_been_made.once
  end

  {
    'a refused token' => [401, 190, nil, :token_refused],
    'a missing permission' => [403, 200, nil, :access_lost],
    'an ad account the token cannot see' => [400, 100, 33, :access_lost],
    'too much data' => [400, 100, 1_487_534, :too_much_data],
    'a request to reduce the data' => [500, 1, nil, :too_much_data],
    'the limit of the app' => [400, 4, 1_504_022, :limit],
    'the limit of the ad account' => [400, 80_000, 2_446_079, :limit],
    'an internal error' => [500, 2, nil, :unavailable]
  }.each do |title, (status, code, subcode, reason)|
    it "tells #{title} apart" do
      stub_request(:get, insights).with(query: hash_including({})).to_return(status: status, body: meta_ads_error(code, subcode: subcode))

      expect { rows }.to raise_error(having_reason(reason))
    end
  end

  it 'treats a timeout as Meta being unavailable' do
    stub_request(:get, insights).with(query: hash_including({})).to_timeout

    expect { rows }.to raise_error(having_reason(:unavailable))
  end

  it 'waits the time Meta says when the limit is hit' do
    freeze_time
    stub_request(:get, insights).with(query: hash_including({})).to_return(
      status: 400, body: meta_ads_error(17), headers: { 'X-Ad-Account-Usage' => '{"acc_id_util_pct":100,"reset_time_duration":600}' }
    )

    expect { rows }.to raise_error(Crm::AdSpend::Error) { |error| expect(error.retry_at).to eq(10.minutes.from_now) }
  end

  it 'stops between periods when the limit is close' do
    stub_request(:get, insights).with(query: hash_including({}))
                                .to_return(body: meta_ads_body([]), headers: { 'X-FB-Ads-Insights-Throttle' => '{"acc_id_util_pct":76}' })

    expect { rows }.not_to raise_error
    expect { source.pause_if_close_to_limit! }.to raise_error(having_reason(:limit))
  end

  it 'lists the ad accounts of the token' do
    stub_request(:get, "#{MetaAdsHelpers::GRAPH}/me/adaccounts").with(query: hash_including({})).to_return(
      body: { data: [{ id: 'act_2', account_id: '2', name: 'Loja', currency: 'USD', timezone_name: 'America/New_York', account_status: 101 },
                     { id: 'act_1', account_id: '1', name: 'Clínica', currency: 'BRL', timezone_name: 'America/Sao_Paulo', account_status: 1 },
                     { id: 'act_x', account_id: '../x' }] }.to_json
    )

    expect(source.ad_accounts).to eq([
                                       { external_id: '1', name: 'Clínica', currency: 'BRL', time_zone: 'America/Sao_Paulo', active: true },
                                       { external_id: '2', name: 'Loja', currency: 'USD', time_zone: 'America/New_York', active: false }
                                     ])
  end
end
