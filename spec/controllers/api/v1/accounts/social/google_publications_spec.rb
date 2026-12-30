require 'rails_helper'

# The posts to Google Business in the pages of the social networks. Google is never called here.
RSpec.describe 'Social publications to Google Business', type: :request do
  let(:account) { create(:account, reporting_timezone: 'Brasilia') }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:connection) { create(:google_business_connection, :connected, account: account) }
  let(:profile) { create(:google_business_profile, google_business_connection: connection, title: 'Loja Azul') }
  let(:page) { create(:channel_facebook_page, account: account, page_id: 'page-1', inbox: create(:inbox, account: account)).inbox }
  let(:base) { "/api/v1/accounts/#{account.id}/social/publications" }

  before { stub_request(:post, %r{graph.facebook.com/.*/subscribed_apps}).to_return_json(body: { success: true }) }

  def call(method, url = base, user: admin, **params)
    public_send(method, url, params: params, headers: user.create_new_auth_token, as: (:json unless method == :get))
    response.parsed_body
  end

  def ids(**params)
    call(:get, **params)['payload'].pluck('id')
  end

  # Someone whose role lets them take care of the social networks.
  def manager
    role = create(:custom_role, account: account, permissions: %w[conversation_manage social_manage])
    create(:user, account: account, role: :agent).tap { |user| account.account_users.find_by(user: user).update!(custom_role: role) }
  end

  it 'schedules an event for a profile, and shows it with its network' do
    event = { topic: 'event', title: 'Feira', starts_at: '2027-03-02T09:00', ends_at: '2027-03-02T18:00' }
    travel_to(Time.utc(2027, 3, 1, 12)) do
      call(:post, request_id: SecureRandom.uuid, caption: 'Promo', google_profile_ids: [profile.id], google_post: event,
                  send: 'schedule', scheduled_at: '2027-03-01T10:00')
    end

    expect(response).to have_http_status(:created)
    payload = response.parsed_body['payload']
    expect(payload).to include('status' => 'scheduled', 'google_post' => event.stringify_keys)
    expect(payload['targets'].sole).to include('network' => 'google', 'google_profile_id' => profile.id, 'inbox_id' => nil,
                                               'name' => 'Loja Azul', 'label' => 'Google (Loja Azul)')
  end

  it 'offers the profiles apart from the inboxes, with whether they can post now' do
    page
    profile
    lost = create(:google_business_profile, google_business_connection: connection, title: 'Loja Verde', lost_at: Time.current)
    body = call(:get, "/api/v1/accounts/#{account.id}/social/connections")
    expect(body['payload'].pluck('id')).to eq([page.id])
    expect(body['google_profiles'].map { |place| place.slice('id', 'can_publish', 'network') }).to eq(
      [{ 'id' => profile.id, 'can_publish' => true, 'network' => 'google' }, { 'id' => lost.id, 'can_publish' => false, 'network' => 'google' }]
    )
  end

  it 'finds them by the profile, by the network and by the drafts of its page' do
    google = create(:social_publication, account: account, google_profiles: [profile])
    both = create(:social_publication, account: account, google_profiles: [profile], inboxes: [page])
    facebook = create(:social_publication, account: account, inboxes: [page])
    loose = create(:social_publication, account: account, google_post: { topic: 'offer' })
    empty = create(:social_publication, account: account)

    expect(ids).to contain_exactly(google.id, both.id, facebook.id, loose.id, empty.id)
    expect(ids(google: true)).to contain_exactly(google.id, both.id, loose.id)
    expect(response.parsed_body['meta']).to include('counts' => include('draft' => 3), 'google_profiles' => [include('id' => profile.id)])
    expect(ids(google_profile_id: profile.id)).to contain_exactly(google.id, both.id)
    expect(ids(inbox_id: page.id)).to contain_exactly(both.id, facebook.id)
  end

  it 'finds, opens and changes them in an account without any inbox', :aggregate_failures do
    draft, later, failed, sent = [{}, { status: 'scheduled', scheduled_at: 1.day.from_now }, { status: 'failed' }, { status: 'published' }]
                                 .map { |state| create(:social_publication, account: account, google_profiles: [profile], **state) }
    failed.targets.sole.update!(status: 'failed', error_kind: 'google_refused')
    sent.targets.sole.update!(status: 'published', published_at: Time.utc(2027, 3, 5, 12))

    expect(account.inboxes).to be_empty
    expect({ 'draft' => draft, 'scheduled' => later, 'failed' => failed, 'published' => sent }).to(
      satisfy { |groups| groups.all? { |status, publication| ids(google: true, status: status) == [publication.id] } }
    )
    expect(response.parsed_body['meta']['counts']).to include('draft' => 1, 'scheduled' => 1, 'failed' => 1)
    expect(ids(month: '2027-03')).to eq([sent.id])
    [[:get, draft], [:patch, draft, '', { caption: 'Outra', google_profile_ids: [profile.id], send: 'draft' }],
     [:post, later, '/cancel'], [:post, failed, '/retry'], [:delete, draft]].each do |method, publication, action, params|
      call(method, "#{base}/#{publication.id}#{action}", **params.to_h)
      expect(response).to have_http_status(:success), "#{method} #{action} #{response.body}"
    end
    expect(later.reload).to be_draft
  end

  # What also went to another network is already in the calendar, as a post of it.
  it 'keeps in the calendar what went out only to Google' do
    sent, both = [[], [page]].map do |inboxes|
      create(:social_publication, account: account, status: 'published', google_profiles: [profile], inboxes: inboxes).tap do |publication|
        publication.targets.each { |target| target.update!(status: 'published', published_at: Time.utc(2027, 3, 5, 12)) }
      end
    end

    expect(ids(month: '2027-03')).to eq([sent.id])
    expect(response.parsed_body['payload'].sole).to include('published_at' => Time.utc(2027, 3, 5, 12).to_i)
    expect(ids(month: '2027-03', google_profile_id: profile.id)).to contain_exactly(sent.id, both.id)
    expect(ids(month: '2027-04')).to eq([])
  end

  it 'is only for administrators' do
    page.inbox_members.create!(user: (agent = manager))
    google = create(:social_publication, account: account, google_profiles: [profile])
    both = create(:social_publication, account: account, google_profiles: [profile], inboxes: [page])
    facebook = create(:social_publication, account: account, inboxes: [page])

    body = call(:get, user: agent)
    expect(body['payload'].pluck('id')).to eq([facebook.id])
    expect(body['meta']['google_profiles']).to eq([])
    [google, both].each do |publication|
      call(:get, "#{base}/#{publication.id}", user: agent)
      expect(response).to have_http_status(:not_found)
    end
    body = call(:post, user: agent, request_id: SecureRandom.uuid, caption: 'Promo', google_profile_ids: [profile.id], send: 'now')
    expect(body['error']).to eq(I18n.t('social.publications.errors.inbox_gone'))
  end

  it 'opens without Instagram nor Facebook in the plan, for who has a profile' do
    allow(AccountModules).to receive(:enabled?).and_call_original
    %w[channel_instagram channel_facebook].each { |name| allow(AccountModules).to receive(:enabled?).with(account, name).and_return(false) }
    call(:get)
    expect(response).not_to have_http_status(:ok)
    profile
    call(:get)
    expect(response).to have_http_status(:ok)
  end
end
