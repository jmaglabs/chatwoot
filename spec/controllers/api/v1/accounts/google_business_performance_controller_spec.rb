require 'rails_helper'

RSpec.describe 'Google Business performance API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:connection) { create(:google_business_connection, :connected, account: account) }
  let(:profile) { create(:google_business_profile, google_business_connection: connection, location_name: 'locations/2') }
  let(:google) { 'https://businessprofileperformance.googleapis.com/v1/locations/2' }

  before do
    travel_to Time.utc(2026, 12, 30, 15)
    stub_request(:post, 'https://oauth2.googleapis.com/token').to_return_json(body: { access_token: 'token' })
  end

  # The same name many times in one address.
  around do |example|
    notation = WebMock::Config.instance.query_values_notation
    WebMock::Config.instance.query_values_notation = :flat_array
    example.run
  ensure
    WebMock::Config.instance.query_values_notation = notation
  end

  def show(path = '', user: admin, **params)
    get "/api/v1/accounts/#{account.id}/google_business_profiles/#{profile.id}/performance#{path}", params: params,
                                                                                                    headers: user.create_new_auth_token
    response.parsed_body
  end

  def series(metric, values)
    points = values.map { |date, value| { date: { year: 2026, month: 12, day: date }, value: value }.compact }
    { dailyMetric: metric, timeSeries: { datedValues: points } }
  end

  it 'adds up the days that Google counted, and the same number of days before' do
    metrics = [series('BUSINESS_IMPRESSIONS_DESKTOP_SEARCH', 20 => '3', 27 => '10', 28 => nil, 29 => nil),
               series('BUSINESS_IMPRESSIONS_MOBILE_SEARCH', 27 => '5'), series('CALL_CLICKS', 21 => '2', 14 => '7', 13 => '9')]
    request = stub_request(:get, /fetchMultiDailyMetricsTimeSeries/).with do |sent|
      asked = URI.decode_www_form(sent.uri.query)
      asked.count { |name, _| name == 'dailyMetrics' } == 10 && asked.include?(['dailyRange.start_date.day', '10']) &&
        asked.include?(['dailyRange.end_date.day', '29'])
    end.to_return_json(body: { multiDailyMetricTimeSeries: [{ dailyMetricTimeSeries: metrics }] })

    body = show(days: 7)
    expect(request).to have_been_requested
    # Google did not count the 28th and the 29th yet.
    expect(body).to include('days' => 7, 'from' => '2026-12-21', 'to' => '2026-12-27')
    expect(body['totals']).to include('views_search' => 15, 'views_maps' => 0, 'calls' => 2)
    expect(body['previous']).to include('views_search' => 3, 'calls' => 7)
    expect(body['daily'].size).to eq(7)
    expect(body['daily'].last).to include('date' => '2026-12-27', 'views_search' => 15, 'calls' => 0)
  end

  it 'is all zero for a profile without numbers' do
    stub_request(:get, "#{google}:fetchMultiDailyMetricsTimeSeries").with(query: hash_including({})).to_return_json(body: {})
    body = show(days: 5)
    expect(body['days']).to eq(30)
    expect(body['totals'].values.uniq).to eq([0])
  end

  it 'shows the words people searched in the last whole months' do
    stub_request(:get, "#{google}/searchkeywords/impressions/monthly")
      .with(query: { 'monthlyRange.start_month.year' => 2026, 'monthlyRange.start_month.month' => 9, 'monthlyRange.end_month.year' => 2026,
                     'monthlyRange.end_month.month' => 11, 'pageSize' => 100 })
      .to_return_json(body: { searchKeywordsCounts: [{ searchKeyword: 'rara', insightsValue: { threshold: '15' } },
                                                     { searchKeyword: 'loja', insightsValue: { value: '12' } },
                                                     { searchKeyword: 'móveis', insightsValue: { value: '40' } }] })

    expect(show('/keywords')).to eq(
      'from' => '2026-09-01', 'to' => '2026-11-01',
      'keywords' => [{ 'term' => 'móveis', 'count' => 40, 'below' => false }, { 'term' => 'loja', 'count' => 12, 'below' => false },
                     { 'term' => 'rara', 'count' => 15, 'below' => true }]
    )
  end

  it 'says which API is off in the project of Google' do
    refusal = { error: { status: 'PERMISSION_DENIED', details: [{ reason: 'SERVICE_DISABLED' }] } }
    stub_request(:get, "#{google}:fetchMultiDailyMetricsTimeSeries").with(query: hash_including({})).to_return_json(status: 403, body: refusal)
    expect(show).to include('code' => 'api_disabled', 'message' => a_string_including('Business Profile Performance API'))

    stub_request(:get, "#{google}:fetchMultiDailyMetricsTimeSeries").with(query: hash_including({})).to_return_json(status: 403, body: {})
    expect(show['code']).to eq('profile_denied')
  end

  it 'is only for administrators' do
    show(user: create(:user, account: account, role: :agent))
    expect(response).to have_http_status(:unauthorized)
  end
end
