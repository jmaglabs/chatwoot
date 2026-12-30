require 'rails_helper'

# Google and the AI are always simulated.
RSpec.describe 'Google Business reviews with AI', :google_ads, :google_business, type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:connection) { create(:google_business_connection, :connected, account: account) }
  let(:profile) { create(:google_business_profile, google_business_connection: connection, location_name: 'locations/10', title: 'Padaria') }
  let(:review) { create(:google_business_review, google_business_profile: profile, external_id: 'a', comment: 'Texto a') }
  let(:url) { "/api/v1/accounts/#{account.id}/google_business_reviews" }
  let(:suggestion_url) { "#{url}/#{review.id}/suggestion" }
  let(:review_url) { "#{GoogleBusinessHelpers::REVIEWS}/accounts/1/locations/10/reviews/a" }

  before do
    google_app
    stub_google_token
    stub_request(:get, review_url).to_return(body: google_review('a').to_json)
  end

  def call(method, path = url, user: agent, **params)
    public_send(method, path, params: params, headers: user.create_new_auth_token, as: (:json unless method == :get))
  end

  def body
    response.parsed_body
  end

  describe 'the queue' do
    it 'shows what the AI wrote, and why it has no text' do
      create(:google_business_review_suggestion, google_business_review: review)
      failed = create(:google_business_review, google_business_profile: profile, reviewed_at: 2.days.ago)
      create(:google_business_review_suggestion, google_business_review: failed, status: 'failed', category: nil, text: nil,
                                                 error_code: 'ai_unreadable')
      refused = create(:google_business_review, google_business_profile: profile)
      create(:google_business_review_suggestion, google_business_review: refused, status: 'refused')

      call(:get, status: 'suggested')
      expect(body['payload'].pluck('id')).to eq([review.id, failed.id])
      expect(body['payload'].first['suggestion']).to eq('status' => 'waiting', 'category' => 'positive', 'text' => 'Resposta de teste da IA',
                                                        'error_code' => nil, 'error' => nil)
      expect(body['payload'].second['suggestion']).to include('text' => nil, 'error' => I18n.t('google_business.errors.ai_unreadable'))
      expect(body['meta']['ai']).to eq('active' => false, 'waiting' => 2, 'problem' => nil)

      call(:get, status: 'awaiting')
      expect(body['payload'].find { |item| item['id'] == refused.id }['suggestion']).to be_nil
    end

    it 'says why the AI is not writing' do
      profile.update!(ai_mode: 'suggest')
      review
      call(:get)
      expect(body['meta']['ai']).to eq('active' => true, 'waiting' => 0, 'problem' => 'provider_missing')
    end
  end

  describe 'deciding' do
    before { create(:google_business_review_suggestion, google_business_review: review) }

    it 'publishes what the agent approves' do
      sent = stub_request(:put, "#{review_url}/reply").to_return(body: '{}')
      call(:patch, suggestion_url, text: 'Com ajuste', version: review.version)

      expect(response).to have_http_status(:ok)
      expect(body).to include('awaiting_reply' => false, 'suggestion' => nil)
      expect(body['reply']).to include('text' => 'Com ajuste', 'user_name' => agent.available_name, 'by_ai' => false)
      expect(sent).to have_been_requested.once
    end

    it 'refuses without telling Google, once' do
      call(:delete, suggestion_url)
      expect(response).to have_http_status(:ok)
      expect(body).to include('awaiting_reply' => true, 'suggestion' => nil)
      expect(GoogleBusinessReviewEvent.sole).to have_attributes(kind: 'refused', user: agent)

      call(:delete, suggestion_url)
      expect(response).to have_http_status(:unprocessable_entity)
      expect(body).to include('code' => 'suggestion_decided', 'review' => hash_including('id' => review.id))
      expect(a_request(:any, /google/)).not_to have_been_made
    end

    it 'refuses nothing while the answer is on its way, and does not show how it is in the meantime' do
      GoogleBusiness::ReviewReply.exclusively(review) { call(:delete, suggestion_url) }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(body).to eq('code' => 'reply_busy', 'message' => I18n.t('google_business.errors.reply_busy'))
      expect(review.suggestion.reload.status).to eq('waiting')
      expect(GoogleBusinessReviewEvent.count).to eq(0)
    end

    it 'is not for a role that cannot answer, nor for another account' do
      reader = create(:user)
      create(:account_user, account: account, user: reader, role: :agent,
                            custom_role: create(:custom_role, account: account, permissions: %w[conversation_manage attendance_view]))
      outsider = create(:user, account: create(:account), role: :administrator)
      [reader, outsider].product(%i[patch delete]).each do |user, method|
        call(method, suggestion_url, user: user, text: 'x', version: review.version)
        expect(response).to have_http_status(:unauthorized)
      end
      expect(a_request(:any, /google/)).not_to have_been_made
    end
  end

  describe 'the settings of the profile' do
    let(:settings_url) { "/api/v1/accounts/#{account.id}/google_business_profiles/#{profile.id}" }

    it 'starts off and changes only by an administrator' do
      expect(profile.ai_mode).to eq('off')
      call(:patch, settings_url, ai_mode: 'auto')
      expect(response).to have_http_status(:unauthorized)

      call(:patch, settings_url, user: admin, ai_mode: 'suggest', ai_instructions: 'Seja breve.')
      expect(response).to have_http_status(:ok)
      expect(body['connections'].sole['profiles'].sole).to include('ai_mode' => 'suggest', 'ai_instructions' => 'Seja breve.')
      expect(body['ai_problem']).to eq('provider_missing')
      expect(profile.reload.ai_since).to be_present
    end

    it 'refuses a mode that does not exist, a long text and the profile of another account' do
      [{ ai_mode: 'always' }, { ai_instructions: 'a' * 4001 }].each do |params|
        call(:patch, settings_url, user: admin, **params)
        expect(response).to have_http_status(:unprocessable_entity)
      end
      other = create(:google_business_profile)
      call(:patch, settings_url.sub(%r{/\d+\z}, "/#{other.id}"), user: admin, ai_mode: 'auto')
      expect(response).to have_http_status(:not_found)
      expect([profile.reload.ai_mode, other.reload.ai_mode]).to eq(%w[off off])
    end
  end

  describe 'the old reviews' do
    let(:backlog_url) { "#{url}/backlog" }

    it 'is only for administrators' do
      %i[get post delete].each do |method|
        call(method, backlog_url, count: 1)
        expect(response).to have_http_status(:unauthorized)
      end
    end

    it 'shows how many and how much without spending' do
      review
      call(:get, backlog_url, user: admin)
      expect(body['estimate']).to include('count' => 1, 'problem' => 'provider_missing')
      expect(body['run']).to be_nil
      expect(CrmAiBackgroundRun.count).to eq(0)
    end

    it 'prepares what was confirmed, one run at a time, and stops when asked' do
      review
      call(:post, backlog_url, user: admin, count: 0)
      expect(response).to have_http_status(:unprocessable_entity)

      call(:post, backlog_url, user: admin, count: 1, profile_id: profile.id)
      expect(body['run']).to include('status' => 'running', 'total' => 1, 'profile_id' => profile.id, 'profile_title' => profile.title)
      expect(GoogleBusiness::PrepareSuggestionsJob).to have_been_enqueued.once

      call(:post, backlog_url, user: admin, count: 1)
      expect(response).to have_http_status(:unprocessable_entity)

      # From the page of another profile: stops it, and counts the ones of that page.
      other = create(:google_business_profile, google_business_connection: profile.google_business_connection)
      call(:delete, "#{backlog_url}?profile_id=#{other.id}", user: admin)
      expect(body['run']).to include('stopped' => 'cancelled')
      expect(body['estimate']).to include('count' => 0)
    end
  end
end
