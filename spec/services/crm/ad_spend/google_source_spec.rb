require 'rails_helper'

RSpec.describe Crm::AdSpend::GoogleSource, :google_ads do
  let(:connection) { create(:crm_google_connection, :connected, account: create(:account, locale: 'pt_BR')) }
  let(:source) { described_class.new(connection) }
  let(:day) { Date.new(2026, 12, 18) }

  before do
    google_app
    stub_google_token
  end

  def pages(login_id: nil)
    rows = []
    described_class.new(connection, login_id: login_id).each_spend_page('111', day - 1, day) { |page| rows.concat(page) }
    rows
  end

  def problem
    yield
    nil
  rescue Crm::AdSpend::Error => e
    e
  end

  describe '#ad_accounts' do
    it 'lists the ones the login reaches and the ones under a manager, once each' do
      stub_google_logins('111' => { descriptiveName: 'Zeta' }, '999' => {})
      stub_google_search('999') do |body|
        clients = [{ customerClient: google_account('111') }, { customerClient: google_account('222', descriptiveName: 'alfa') }]
        { results: body['query'].include?('FROM customer_client') ? clients : [{ customer: google_account('999', manager: true) }] }
      end

      expect(source.ad_accounts).to eq(
        [{ external_id: '222', name: 'alfa', currency: 'BRL', time_zone: 'America/Sao_Paulo', active: true, login_external_id: '999' },
         { external_id: '111', name: 'Zeta', currency: 'BRL', time_zone: 'America/Sao_Paulo', active: true, login_external_id: nil }]
      )
    end

    it 'asks for a login with many ad accounts in small groups, up to the limit' do
      stub_const("#{described_class}::MAX_LOGINS", 7)
      stub_google_logins((1..9).to_h { |number| ["10#{number}", { descriptiveName: "Conta #{number}" }] })

      expect(source.ad_accounts.pluck(:external_id)).to eq(%w[101 102 103 104 105 106 107])
      expect(a_request(:post, GoogleAdsHelpers::TOKEN)).to have_been_made.once
    end

    it 'skips a closed ad account and stops for any other problem' do
      stub_google_logins('111' => {}, '222' => {})
      closed = stub_request(:post, "#{GoogleAdsHelpers::ADS}/customers/222/googleAds:search")
      closed.to_return(status: 403, body: google_error('CUSTOMER_NOT_ENABLED').to_json)
      expect(source.ad_accounts.pluck(:external_id)).to eq(['111'])

      closed.to_return(status: 503, body: '')
      expect(problem { described_class.new(connection).ad_accounts }.reason).to eq(:unavailable)
    end
  end

  describe '#each_spend_page' do
    it 'reads each ad per day, in money, page by page' do
      stub_google_search('111') do |body|
        next { results: [] } if body['query'].include?('FROM campaign ')
        next { results: [google_ad_row(details: { name: 'Com nome' })], nextPageToken: 'p2' } if body['pageToken'].nil?

        { results: [google_ad_row(date: '2026-12-17', details: { id: '6002', responsiveSearchAd: { headlines: [{ text: 'Título' }] } })] }
      end

      rows = pages
      expect(rows.first).to eq(date: day, external_ad_id: '6001', ad_name: 'Com nome', external_adset_id: '8001', adset_name: 'Grupo',
                               external_campaign_id: '7001', campaign_name: 'Campanha', spend: BigDecimal('12.34'), impressions: 100, clicks: 5,
                               currency: 'BRL')
      expect(rows.second).to include(external_ad_id: '6002', ad_name: 'Título', date: day - 1)
    end

    it 'takes by campaign only what has no ad, so nothing counts twice' do
      stub_google_search('111') do |body|
        next { results: [google_ad_row(campaign: '7001')] } unless body['query'].include?('FROM campaign ')

        { results: [google_campaign_row(id: '7001', type: 'LOCAL'), google_campaign_row(id: '7002', type: 'PERFORMANCE_MAX'),
                    google_campaign_row(id: '7003', type: 'SEARCH')] }
      end

      expect(pages.pluck(:external_ad_id)).to eq(%w[6001 campaign-7002])
      expect(pages.last).to include(ad_name: 'Campanha 7002', external_campaign_id: '7002', external_adset_id: nil, spend: BigDecimal('12.34'))
    end

    it 'only reads, through the manager when there is one, with the token out of the address' do
      stub_google_search('111') { { results: [] } }

      pages(login_id: '999')

      expect(a_request(:post, "#{GoogleAdsHelpers::ADS}/customers/111/googleAds:search")
        .with(headers: { 'Authorization' => 'Bearer fake-access-token', 'Login-Customer-Id' => '999' })
        .with { |request| JSON.parse(request.body)['query'].start_with?('SELECT ') }).to have_been_made.twice
      expect(a_request(:any, /token=/)).not_to have_been_made
      expect(a_request(:post, GoogleAdsHelpers::TOKEN)).to have_been_made.once
    end
  end

  describe 'when Google refuses' do
    def answer(status, body)
      stub_request(:post, "#{GoogleAdsHelpers::ADS}/customers/111/googleAds:search").to_return(status: status, body: body.to_json)
      problem { pages }
    end

    it 'says why in a way the reading understands' do
      travel_to Time.utc(2026, 12, 18, 15)
      expect(answer(401, google_error('OAUTH_TOKEN_REVOKED', status: 'UNAUTHENTICATED')).reason).to eq(:token_refused)
      expect(answer(403, google_error('USER_PERMISSION_DENIED')).reason).to eq(:access_lost)
      expect(answer(429, google_error('x', status: 'RESOURCE_EXHAUSTED'))).to have_attributes(reason: :limit, retry_at: 1.hour.from_now)
      expect(answer(504, google_error('x', status: 'DEADLINE_EXCEEDED')).reason).to eq(:too_much_data)
      expect(answer(500, {})).to have_attributes(reason: :unavailable, message: 'HTTP 500')
      expect(answer(400, google_error('x', message: 'Outro problema', status: 'INVALID_ARGUMENT')))
        .to have_attributes(reason: :unavailable, message: 'Outro problema')
    end

    it 'says what the Google Cloud project still needs' do
      %w[DEVELOPER_TOKEN_NOT_APPROVED CLOUD_PROJECT_NOT_APPROVED_FOR_PRODUCTION].each do |code|
        expect(answer(403, google_error(code))).to have_attributes(reason: :not_ready, message: include('Explorer'))
      end
      disabled = { error: { status: 'PERMISSION_DENIED', message: 'x', details: [{ reason: 'SERVICE_DISABLED' }] } }
      expect(answer(403, disabled)).to have_attributes(reason: :not_ready, message: include('desligada'))
    end

    it 'tells an expired login from a wrong Google app' do
      stub_google_token(status: 400, body: { error: 'invalid_grant' })
      expect(problem { pages }).to have_attributes(reason: :token_refused, message: include('Conecte de novo'))

      stub_google_token(status: 401, body: { error: 'invalid_client' })
      expect(problem { pages }).to have_attributes(reason: :not_ready, message: include('Super Admin'))
    end

    it 'never repeats a token in the message' do
      expect(answer(400, google_error('x', message: 'bad fake-access-token and fake-refresh-token')).message).not_to match(/fake-/)
    end

    it 'asks for fewer days when the reading takes too long, not when the login does' do
      stub_request(:post, "#{GoogleAdsHelpers::ADS}/customers/111/googleAds:search").to_raise(Net::ReadTimeout)
      expect(problem { pages }.reason).to eq(:too_much_data)
      stub_request(:post, GoogleAdsHelpers::TOKEN).to_raise(Net::ReadTimeout)
      expect(problem { pages }.reason).to eq(:unavailable)
    end
  end

  describe 'a complete reading' do
    let!(:ad_account) { create(:crm_ad_account, account: connection.account, platform: 'google', external_id: '111') }

    before { travel_to Time.utc(2026, 12, 18, 15) }

    it 'saves the cost as a Google ad' do
      stub_google_search('111') do |body|
        { results: body['query'].include?('FROM campaign ') || body['query'].exclude?('2026-12-18') ? [] : [google_ad_row] }
      end

      expect(Crm::AdSpend::Sync.new(ad_account).perform).to eq(:done)
      expect(CrmAdSpend.sole).to have_attributes(account_id: connection.account_id, platform: 'google', external_ad_id: '6001',
                                                 spend: BigDecimal('12.34'))
    end

    it 'marks the login as refused and e-mails the administrators once' do
      stub_google_token(status: 400, body: { error: 'invalid_grant' })

      expect { expect(Crm::AdSpend::Sync.new(ad_account).perform).to eq(:stopped) }
        .to have_enqueued_mail(AdministratorNotifications::GoogleAdsMailer, :alert).once
      expect(connection.reload).to have_attributes(token_status: 'invalid', token_error: include('Conecte de novo'))
      expect { Crm::AdSpend::Sync.new(ad_account.reload).perform }.not_to have_enqueued_mail
    end

    it 'shows what the project needs and keeps the login' do
      stub_request(:post, "#{GoogleAdsHelpers::ADS}/customers/111/googleAds:search")
        .to_return(status: 403, body: google_error('DEVELOPER_TOKEN_NOT_APPROVED').to_json)

      expect { expect(Crm::AdSpend::Sync.new(ad_account).perform).to eq(:failed) }.not_to have_enqueued_mail
      expect(ad_account.reload).to have_attributes(sync_status: 'error', sync_error: include('Explorer'))
      expect(connection.reload.token_status).to eq('ok')
    end
  end
end
