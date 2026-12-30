require 'rails_helper'

RSpec.describe 'Google Business reviews', :google_ads, :google_business, type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:connection) { create(:google_business_connection, :connected, account: account) }
  let(:profile) { create(:google_business_profile, google_business_connection: connection, location_name: 'locations/10', title: 'Padaria') }
  let(:url) { "/api/v1/accounts/#{account.id}/google_business_reviews" }

  def call(method, path = url, user: agent, **params)
    public_send(method, path, params: params, headers: user.create_new_auth_token, as: (:json unless method == :get))
  end

  def ids
    response.parsed_body['payload'].pluck('id')
  end

  def review(**)
    create(:google_business_review, google_business_profile: profile, **)
  end

  it 'lists the reviews of the account with filters, the last changed first' do
    old_negative = review(rating: 2, reviewed_at: 3.days.ago)
    replied = review(reply_text: 'Obrigado', replied_by: admin)
    rejected = review(rating: 3, reply_text: 'x', reply_state: 'rejected', reply_violation: 'PROFANITY', reviewed_at: 2.days.ago)
    other_profile = create(:google_business_review, reviewed_at: 4.days.ago,
                                                    google_business_profile: create(:google_business_profile, google_business_connection: connection))
    create(:google_business_review)

    call(:get)
    expect(ids).to eq([replied, rejected, old_negative, other_profile].map(&:id))
    expect(response.parsed_body['payload'].first).to include('profile_title' => 'Padaria', 'rating' => 5, 'awaiting_reply' => false,
                                                             'version' => replied.version)
    expect(response.parsed_body['payload'].first['reply']).to include('text' => 'Obrigado', 'user_name' => admin.available_name)
    expect(response.parsed_body['meta']['profiles'].size).to eq(2)

    { { rating: 'negative' } => [rejected, old_negative], { rating: 5 } => [replied, other_profile], { status: 'replied' } => [replied],
      { status: 'rejected' } => [rejected], { status: 'awaiting', profile_id: profile.id } => [rejected, old_negative] }.each do |filters, expected|
      call(:get, **filters)
      expect(ids).to eq(expected.map(&:id))
    end
  end

  it 'takes any page number' do
    saved = review
    { '9' * 30 => [], '-1' => [saved.id], 'x' => [saved.id] }.each do |page, expected|
      call(:get, page: page)
      expect(response).to have_http_status(:ok)
      expect(ids).to eq(expected)
    end
  end

  it 'counts for the menu, without the profiles that the login lost' do
    call(:get, "#{url}/summary")
    expect(response.parsed_body).to eq('available' => false, 'awaiting' => 0, 'negative_awaiting' => 0)

    review(rating: 1)
    review
    review(rating: 1, reply_text: 'x')
    create(:google_business_review)
    call(:get, "#{url}/summary")
    expect(response.parsed_body).to eq('available' => true, 'awaiting' => 2, 'negative_awaiting' => 1)

    profile.update!(lost_at: Time.current)
    call(:get, "#{url}/summary")
    expect(response.parsed_body).to eq('available' => false, 'awaiting' => 0, 'negative_awaiting' => 0)
    call(:get)
    expect(ids).to be_empty
    expect(response.parsed_body['meta']).to include('profiles' => [], 'lost_profiles' => [{ 'id' => profile.id, 'title' => 'Padaria' }])
  end

  it 'reads everything again, of every login that works, only for an administrator' do
    call(:post, "#{url}/sync")
    expect(response).to have_http_status(:unauthorized)

    call(:post, "#{url}/sync", user: admin)
    expect(response).to have_http_status(:unprocessable_entity)

    fallen = create(:google_business_connection, :connected, account: account, token_status: 'invalid', token_error: 'Conecte de novo')
    call(:post, "#{url}/sync", user: admin)
    expect(response.parsed_body['message']).to eq('Conecte de novo')

    working = [connection, create(:google_business_connection, :connected, account: account)]
    call(:post, "#{url}/sync", user: admin)
    expect(response).to have_http_status(:accepted)
    working.each { |login| expect(GoogleBusiness::SyncReviewsJob).to have_been_enqueued.with(login.id, full: true) }
    expect(GoogleBusiness::SyncReviewsJob).not_to have_been_enqueued.with(fallen.id, full: true)
  end

  describe 'the answer' do
    let(:saved) { review(external_id: 'a', comment: 'Texto a', rating: 5) }
    let(:reply_url) { "#{url}/#{saved.id}/reply" }
    let(:review_url) { "#{GoogleBusinessHelpers::REVIEWS}/accounts/1/locations/10/reviews/a" }

    before do
      google_app
      stub_google_token
      stub_request(:get, review_url).to_return(body: google_review('a').to_json)
      stub_request(:any, "#{review_url}/reply").to_return(body: '{}')
    end

    it 'comes from an agent; editing and deleting are for administrators' do
      call(:post, reply_url, text: 'Obrigado', version: saved.version)
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['reply']).to include('text' => 'Obrigado', 'user_name' => agent.available_name)

      version = response.parsed_body['version']
      stub_request(:get, review_url).to_return(body: google_review('a', reply: { comment: 'Obrigado' }).to_json)
      %i[patch delete].each do |method|
        call(method, reply_url, text: 'Outro', version: version)
        expect(response).to have_http_status(:unauthorized)
      end

      call(:patch, reply_url, user: admin, text: 'Outro', version: version)
      expect(response.parsed_body['reply']['text']).to eq('Outro')
      stub_request(:get, review_url).to_return(body: google_review('a', reply: { comment: 'Outro' }).to_json)
      call(:delete, reply_url, user: admin, version: response.parsed_body['version'])
      expect(response.parsed_body['reply']).to be_nil
    end

    it 'comes back with the review as it is now when it cannot be sent' do
      stub_request(:get, review_url).to_return(body: google_review('a', stars: 'ONE').to_json)
      call(:post, reply_url, text: 'Obrigado', version: saved.version)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('code' => 'review_changed', 'message' => I18n.t('google_business.errors.review_changed'))
      expect(response.parsed_body['review']).to include('rating' => 1, 'version' => saved.reload.version)

      stub_request(:get, review_url).to_return(status: 404, body: '{}')
      call(:post, reply_url, text: 'Obrigado', version: saved.version)
      expect(response.parsed_body).to include('code' => 'review_gone', 'review' => nil)
    end

    it 'is only from who may see the reviews' do
      role = create(:custom_role, account: account, permissions: %w[conversation_manage conversation_reply])
      agent.account_users.find_by(account: account).update!(custom_role: role)
      call(:post, reply_url, text: 'Obrigado', version: saved.version)

      expect(response).to have_http_status(:unauthorized)
      expect(a_request(:any, /google/)).not_to have_been_made
    end

    it 'is not for another account' do
      outsider = create(:user, account: create(:account), role: :administrator)
      call(:post, reply_url, user: outsider, text: 'x', version: saved.version)
      expect(response).to have_http_status(:unauthorized)

      call(:post, "#{url}/#{create(:google_business_review).id}/reply", text: 'x', version: 'x')
      expect(response).to have_http_status(:not_found)
    end
  end
end
