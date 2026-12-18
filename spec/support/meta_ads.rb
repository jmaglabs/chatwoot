# Simulated Marketing API of Meta: no real call is made in the specs.
module MetaAdsHelpers
  GRAPH = 'https://graph.facebook.com/v27.0'.freeze

  def meta_ads_row(overrides = {})
    { campaign_id: '7001', campaign_name: 'Campanha', adset_id: '8001', adset_name: 'Conjunto', ad_id: '6001', ad_name: 'Anúncio',
      spend: '12.34', impressions: '100', clicks: '5', account_currency: 'BRL', date_start: '2026-12-18', date_stop: '2026-12-18' }.merge(overrides)
  end

  def meta_ads_body(rows, after: nil)
    paging = after ? { cursors: { after: after }, next: "#{GRAPH}/act_1/insights?access_token=EAAtesttoken123&after=#{after}" } : {}
    { data: rows, paging: paging }.to_json
  end

  def meta_ads_error(code, subcode: nil, message: 'Erro de teste')
    { error: { message: message, code: code, error_subcode: subcode }.compact }.to_json
  end

  # Answers each period with the block's rows: { |first, last| [rows] }.
  def stub_meta_spend(external_id, headers: {})
    stub_request(:get, "#{GRAPH}/act_#{external_id}/insights").with(query: hash_including({})).to_return do |request|
      range = JSON.parse(request.uri.query_values['time_range'])
      { status: 200, headers: headers, body: meta_ads_body(yield(Date.iso8601(range['since']), Date.iso8601(range['until']))) }
    end
  end

  # Periods asked so far: [[first, last], ...]
  def asked_periods(external_id)
    periods = []
    WebMock::RequestRegistry.instance.requested_signatures.hash.each_key do |request|
      next unless request.uri.path.end_with?("/act_#{external_id}/insights")

      range = JSON.parse(request.uri.query_values['time_range'])
      periods << [Date.iso8601(range['since']), Date.iso8601(range['until'])]
    end
    periods
  end
end

RSpec.configure { |config| config.include MetaAdsHelpers, :meta_ads }
