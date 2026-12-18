# Simulated Google login and Google Ads API: no real call is made in the specs.
module GoogleAdsHelpers
  ADS = 'https://googleads.googleapis.com/v26'.freeze
  TOKEN = 'https://oauth2.googleapis.com/token'.freeze

  def google_app(id: 'fake-client-id', secret: 'fake-client-secret')
    allow(GlobalConfigService).to receive(:load).and_call_original
    allow(GlobalConfigService).to receive(:load).with('GOOGLE_OAUTH_CLIENT_ID', anything).and_return(id)
    allow(GlobalConfigService).to receive(:load).with('GOOGLE_OAUTH_CLIENT_SECRET', anything).and_return(secret)
  end

  def stub_google_token(status: 200, body: { access_token: 'fake-access-token', expires_in: 3600 })
    stub_request(:post, TOKEN).to_return(status: status, body: body.to_json, headers: { 'Content-Type' => 'application/json' })
  end

  def stub_google_search(customer_id, &)
    stub_request(:post, "#{ADS}/customers/#{customer_id}/googleAds:search").to_return do |request|
      { status: 200, body: yield(JSON.parse(request.body), request).to_json }
    end
  end

  # Logins the token reaches directly: { '111' => { details of the ad account } }
  def stub_google_logins(logins)
    names = logins.keys.map { |id| "customers/#{id}" }
    stub_request(:get, "#{ADS}/customers:listAccessibleCustomers").to_return(body: { resourceNames: names }.to_json)
    logins.each { |id, details| stub_google_search(id) { { results: [{ customer: google_account(id, details) }] } } }
  end

  def google_account(id, overrides = {})
    { id: id, descriptiveName: "Conta #{id}", currencyCode: 'BRL', timeZone: 'America/Sao_Paulo', manager: false }.merge(overrides)
  end

  def google_numbers(date:, cost: '12340000', currency: 'BRL')
    { segments: { date: date }, metrics: { costMicros: cost, impressions: '100', clicks: '5' }, customer: { currencyCode: currency } }
  end

  def google_ad_row(date: '2026-12-18', campaign: '7001', details: {}, **)
    { campaign: { id: campaign, name: 'Campanha' }, adGroup: { id: '8001', name: 'Grupo' }, adGroupAd: { ad: { id: '6001' }.merge(details) },
      **google_numbers(date: date, **) }
  end

  def google_campaign_row(id:, type:, date: '2026-12-18', **)
    { campaign: { id: id, name: "Campanha #{id}", advertisingChannelType: type }, **google_numbers(date: date, **) }
  end

  def google_error(code, message: 'Texto do Google', status: 'PERMISSION_DENIED')
    { error: { status: status, message: message, details: [{ errors: [{ errorCode: { someError: code }, message: message }] }] } }
  end
end

RSpec.configure { |config| config.include GoogleAdsHelpers, :google_ads }
