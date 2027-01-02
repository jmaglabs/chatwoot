require 'rails_helper'

# Who gets each block of the overview of the social networks. The numbers themselves: spec/services/social/overview_spec.rb.
# Made-up profiles, posts, comments, reviews and ads: nothing here calls Meta or Google.
RSpec.describe 'Social overview API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:instagram) do
    create(:channel_instagram, account: account, auth_type: 'unified_login', instagram_id: 'ig-1', provider_name: 'minhaloja', expires_at: nil).inbox
  end
  let(:page) { create(:channel_facebook_page, account: account, page_id: 'page-1', inbox: create(:inbox, account: account)).inbox }
  let(:profile) { create(:google_business_profile, account: account, title: 'Loja Centro') }
  let(:base) { "/api/v1/accounts/#{account.id}/social/overview" }
  let(:blocks) { %w[comments posts publications automations reviews ads] }

  before { stub_request(:post, %r{graph.facebook.com/.*/subscribed_apps}).to_return_json(body: { success: true }) }

  def call(user: admin, url: base, **params)
    get url, params: params, headers: user.create_new_auth_token
  end

  def body
    response.parsed_body
  end

  # The blocks that came.
  def given
    blocks.select { |name| body[name] }
  end

  def role(user, *permissions)
    user.account_users.find_by(account: account).update!(custom_role: create(:custom_role, account: account, permissions: permissions))
  end

  # One post with a comment on each network, a review, a scheduled post, an automation and a conversation from an ad.
  def fill
    [instagram, page].each do |inbox|
      create(:instagram_comment, instagram_post: create(:instagram_post, inbox: inbox, like_count: 3, comments_count: 1))
    end
    create(:google_business_review, google_business_profile: profile)
    create(:social_publication, account: account, status: 'scheduled', scheduled_at: 1.day.from_now, inboxes: [instagram])
    create(:instagram_comment_automation, inbox: instagram)
    ad = CrmAd.create!(account: account, source_id: '101', headline: 'Anúncio de teste', first_seen_at: 1.day.ago, last_seen_at: 1.day.ago)
    ad.clicks.create!(account: account, clicked_at: 1.day.ago)
  end

  it 'asks for a login' do
    get base

    expect(response).to have_http_status(:unauthorized)
  end

  it 'gives an administrator every block of what the account has' do
    fill

    call

    expect(response).to have_http_status(:ok)
    expect(given).to eq(blocks)
    expect(body).to include(
      'period' => include('days' => 30, 'time_zone' => 'America/Sao_Paulo'),
      'comments' => include('awaiting' => 2, 'received' => { 'value' => 2, 'previous' => 0 }),
      'posts' => include('published' => { 'value' => 2, 'previous' => 0 }, 'likes' => { 'value' => 6, 'previous' => 0 }),
      'publications' => include('any' => true, 'waiting' => include('posts' => { 'scheduled' => 1, 'drafts' => 0, 'failed' => 0 })),
      'automations' => include('total' => 1, 'active' => 1),
      'reviews' => include('awaiting' => 1, 'new' => { 'value' => 1, 'previous' => 0 }),
      'ads' => include('connected' => false, 'conversations' => { 'value' => 1, 'previous' => 0 }),
      'missing' => %w[ads]
    )
    expect(body['connections'].pluck('kind', 'network')).to contain_exactly(%w[inbox instagram], %w[inbox facebook], %w[google google])
  end

  it 'takes the days of the period' do
    call(days: 7)
    expect(body['period']).to include('days' => 7)

    call(days: 90)
    expect(body['period']).to include('days' => 90)

    call(days: 'tudo')
    expect(body['period']).to include('days' => 30)
  end

  describe 'another account' do
    let(:neighbor) { create(:account) }
    let(:outsider) { create(:user, account: neighbor, role: :administrator) }

    it 'does not open the overview of this one' do
      fill

      call(user: outsider)

      expect(response).to have_http_status(:unauthorized)
      expect(body.keys).not_to include(*blocks, 'connections')
    end

    it 'keeps its numbers out of this one' do
      other = create(:channel_instagram, account: neighbor, auth_type: 'unified_login', instagram_id: 'ig-2').inbox
      create(:instagram_comment, instagram_post: create(:instagram_post, inbox: other, like_count: 50, comments_count: 5))
      create(:google_business_review, google_business_profile: create(:google_business_profile, account: neighbor))
      create(:social_publication, account: neighbor, status: 'failed', inboxes: [other])
      create(:instagram_comment_automation, inbox: other)
      create(:crm_ad_spend, ad_account: create(:crm_ad_account, account: neighbor), spend: 80)
      CrmAd.create!(account: neighbor, source_id: '101', headline: 'Anúncio', first_seen_at: 1.day.ago, last_seen_at: 1.day.ago)
           .clicks.create!(account: neighbor, clicked_at: 1.day.ago)

      call

      expect(given).to eq([])
      expect(body).to include('connections' => [], 'missing' => %w[instagram facebook ads])

      # And with the same kind of data here, only what is of this account is counted.
      fill
      call

      expect(body).to include(
        'comments' => include('awaiting' => 2),
        'posts' => include('likes' => { 'value' => 6, 'previous' => 0 }),
        'publications' => include('waiting' => include('posts' => include('failed' => 0))),
        'automations' => include('total' => 1),
        'reviews' => include('awaiting' => 1),
        'ads' => include('connected' => false, 'conversations' => { 'value' => 1, 'previous' => 0 })
      )
    end
  end

  describe 'a person without the system of the social networks' do
    it 'is refused, whatever the role' do
      fill
      agent.account_users.find_by(account: account).update!(systems: %w[chat])

      call(user: agent)

      expect(response).to have_http_status(:forbidden)
      expect(body).to eq('error' => 'You do not have access to the Social media system in this account.', 'code' => 'system_not_allowed')
    end
  end

  describe 'an agent' do
    before { fill }

    it 'gets the comments, the posts and the reviews, and nothing of who manages or administers' do
      create(:inbox_member, inbox: instagram, user: agent)
      create(:inbox_member, inbox: page, user: agent)

      call(user: agent)

      expect(response).to have_http_status(:ok)
      expect(given).to eq(%w[comments posts reviews])
      expect(body['connections'].pluck('kind', 'network')).to contain_exactly(%w[inbox instagram], %w[inbox facebook], %w[google google])
      expect(body['missing']).to eq([])
    end

    it 'gets only the numbers of the inboxes they are a member of' do
      create(:inbox_member, inbox: instagram, user: agent)
      # On the page, which is not theirs: a comment the AI left to the team and a reply of the AI that waits for an OK.
      post = create(:instagram_post, inbox: page)
      create(:instagram_comment, instagram_post: post, ai_note: 'price', ai_tried_at: 1.hour.ago)
      create(:instagram_comment_automation, inbox: page).runs.create!(
        account: account, instagram_comment: create(:instagram_comment, instagram_post: post), person_external_id: 'person-1',
        needs_approval: true, ai_reply: 'Temos sim!'
      )

      call
      expect(body['comments']).to include('awaiting' => 4, 'for_team' => 1, 'to_approve' => 1)

      call(user: agent)

      expect(body['comments']).to include('awaiting' => 1, 'for_team' => 0, 'to_approve' => 0, 'received' => { 'value' => 1, 'previous' => 0 },
                                          'by_network' => { 'instagram' => 1 },
                                          'inboxes' => [{ 'id' => instagram.id, 'awaiting' => 1, 'for_team' => 0, 'to_approve' => 0 }])
      expect(body['posts']).to include('published' => { 'value' => 1, 'previous' => 0 }, 'likes' => { 'value' => 3, 'previous' => 0 })
      expect(body['posts']['top'].pluck('inbox_id')).to eq([instagram.id])
      expect(body['posts']['daily'].last.keys).to eq(%w[date instagram])
      expect(body['connections'].pluck('kind', 'id')).to contain_exactly(['inbox', instagram.id], ['google', profile.id])
    end

    it 'gets only the reviews without an inbox of the networks' do
      create(:inbox_member, inbox: create(:inbox, account: account), user: agent)

      call(user: agent)

      expect(given).to eq(%w[reviews])
      expect(body['connections'].pluck('kind')).to eq(%w[google])
    end
  end

  describe 'a person with a role of their own' do
    before do
      fill
      create(:inbox_member, inbox: instagram, user: agent)
    end

    it 'who manages the networks without answering gets the posts and what was made here, not the comments nor the reviews' do
      role(agent, 'conversation_manage', 'social_manage')

      call(user: agent)

      expect(given).to eq(%w[posts publications])
      expect(body['publications']).to include('any' => true, 'waiting' => include('posts' => include('scheduled' => 1)))
      expect(body['connections'].pluck('kind', 'id')).to eq([['inbox', instagram.id]])
      expect(body['missing']).to eq([])
    end

    it 'who manages the networks sees only what was made for their inboxes' do
      role(agent, 'conversation_manage', 'social_manage')
      create(:social_publication, account: account, status: 'failed', inboxes: [page])
      create(:social_publication, account: account, status: 'draft', inboxes: [instagram, page])
      # What went out yesterday: one post for their inbox, one for the page and one for the two.
      [[instagram], [page], [instagram, page]].each do |inboxes|
        create(:social_publication, account: account, status: 'published', inboxes: inboxes)
          .targets.each { |target| target.update!(status: 'published', published_at: 1.day.ago) }
      end

      call
      expect(body['publications']['made']['posts']).to eq('value' => 3, 'previous' => 0)

      call(user: agent)

      expect(body['publications']['waiting']['posts']).to eq('scheduled' => 1, 'drafts' => 0, 'failed' => 0)
      expect(body['publications']['next'].pluck('networks')).to eq([%w[instagram]])
      expect(body['publications']['made']).to eq('posts' => { 'value' => 1, 'previous' => 0 }, 'stories' => { 'value' => 0, 'previous' => 0 })
    end

    it 'who answers and manages gets both, still without the automations and the ads' do
      role(agent, 'conversation_manage', 'attendance_view', 'social_manage')

      call(user: agent)

      expect(given).to eq(%w[comments posts publications reviews])
    end

    it 'who neither answers nor manages gets no number and no profile' do
      role(agent, 'conversation_manage')

      call(user: agent)

      expect(response).to have_http_status(:ok)
      expect(given).to eq([])
      expect(body).to include('connections' => [], 'missing' => [])
    end
  end

  it 'is not for a bot' do
    fill
    bot = create(:agent_bot, account: account)

    get base, headers: { api_access_token: bot.access_token.token }

    expect(response).to have_http_status(:unauthorized)
  end
end
