require 'rails_helper'

RSpec.describe 'Google Business posts API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:connection) { create(:google_business_connection, :connected, account: account) }
  let(:profile) { create(:google_business_profile, google_business_connection: connection, location_name: 'locations/2') }
  let(:posts) { 'https://mybusiness.googleapis.com/v4/accounts/1/locations/2/localPosts' }

  before { stub_request(:post, 'https://oauth2.googleapis.com/token').to_return_json(body: { access_token: 'token' }) }

  def list(user: admin, of: profile, **params)
    get "/api/v1/accounts/#{account.id}/google_business_profiles/#{of.id}/posts", params: params, headers: user.create_new_auth_token
    response.parsed_body
  end

  it 'shows what is on Google now, a page at a time' do
    offer = { name: 'p/1', topicType: 'OFFER', summary: 'Tudo com desconto', state: 'LIVE', createTime: '2027-01-02T12:00:00Z',
              searchUrl: 'https://local.google.com/place', offer: { couponCode: 'CASA10', redeemOnlineUrl: 'javascript:alert(1)' },
              event: { title: 'Semana da casa', schedule: { startDate: { year: 2027, month: 1, day: 2 }, startTime: { hours: 9 },
                                                            endDate: { year: 2027, month: 1, day: 8 } } },
              media: [{ mediaFormat: 'PHOTO', googleUrl: 'https://lh3.googleusercontent.com/p/1' }] }
    new_kind = { name: 'p/2', topicType: 'ALERT', state: 'SOMETHING_NEW', callToAction: { actionType: 'CALL' } }
    stub_request(:get, posts).with(query: { pageSize: 20, pageToken: 'abc' })
                             .to_return_json(body: { localPosts: [offer, new_kind], nextPageToken: 'def' })

    body = list(page_token: 'abc')
    expect(body['meta']).to eq('next_page_token' => 'def')
    expect(body['payload'].first).to include(
      'topic' => 'offer', 'state' => 'live', 'title' => 'Semana da casa', 'starts_at' => '2027-01-02T09:00', 'ends_at' => '2027-01-08',
      'coupon' => 'CASA10', 'redeem_url' => nil, 'photo_url' => 'https://lh3.googleusercontent.com/p/1', 'permalink' => 'https://local.google.com/place',
      'created_at' => Time.utc(2027, 1, 2, 12).to_i
    )
    expect(body['payload'].last).to include('topic' => 'alert', 'state' => nil, 'action' => 'call', 'text' => nil, 'photo_url' => nil)
  end

  it 'is empty for a profile without posts' do
    stub_request(:get, posts).with(query: hash_including({})).to_return_json(body: {})
    expect(list).to eq('payload' => [], 'meta' => { 'next_page_token' => nil })
  end

  it 'says what Google refused, and marks an expired login' do
    stub_request(:get, posts).with(query: hash_including({})).to_return_json(status: 403, body: { error: { status: 'PERMISSION_DENIED' } })
    expect(list).to eq('message' => I18n.t('google_business.errors.posts_denied'), 'code' => 'posts_denied')

    stub_request(:get, posts).with(query: hash_including({})).to_return_json(status: 401, body: {})
    expect(list['code']).to eq('token_refused')
    expect(connection.reload.token_status).to eq('invalid')
    expect(list['code']).to eq('token_required')
  end

  it 'is only for administrators, and for the profiles of the account' do
    list(user: create(:user, account: account, role: :agent))
    expect(response).to have_http_status(:unauthorized)
    list(of: create(:google_business_profile))
    expect(response).to have_http_status(:not_found)
  end
end
