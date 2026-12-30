require 'rails_helper'

# Google Business: a post that may have gone out is never sent again. Google is always simulated here.
RSpec.describe Social::Publishing::Runner do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:connection) { create(:google_business_connection, :connected, account: account) }
  let(:profile) { create(:google_business_profile, google_business_connection: connection, location_name: 'locations/2') }
  let(:photo) { create(:social_media_file, account: account, width: 1080, height: 1080) }
  let(:media) { [] }
  let(:google_post) { {} }
  let(:link) { nil }
  let(:publication) do
    create(:social_publication, account: account, caption: 'Promo', link: link, google_post: google_post, google_profiles: [profile], media: media)
  end
  let(:target) { publication.targets.sole }
  let(:posts) { 'https://mybusiness.googleapis.com/v4/accounts/1/locations/2/localPosts' }
  let(:name) { 'accounts/1/locations/2/localPosts/3' }
  let(:permalink) { 'https://local.google.com/place?id=1' }
  let!(:token) { stub_request(:post, 'https://oauth2.googleapis.com/token').to_return_json(body: { access_token: 'token' }) }

  before { Social::Publishing::Start.new(publication).now }

  def run(after: 0.seconds)
    travel(after) if after.positive?
    described_class.new(target.reload).perform
    target.reload
  end

  def run_to_the_end
    40.times { target.reload.publishing? ? run(after: 16.minutes) : break }
    target
  end

  def takes(post = { name: name, state: 'PROCESSING' }, status: 200)
    stub_request(:post, posts).to_return_json(status: status, body: post)
  end

  def shows(state, **post)
    stub_request(:get, "https://mybusiness.googleapis.com/v4/#{name}").to_return_json(body: { name: name, state: state, **post })
  end

  def lists(*found)
    stub_request(:get, posts).with(query: hash_including({})).to_return_json(body: { localPosts: found })
  end

  it 'publishes with what the person wrote, and waits for Google to look at it' do
    sending = takes
    shows('PROCESSING')

    expect(run).to have_attributes(status: 'publishing', step: 'confirming', external_id: name)
    expect(sending.with(body: { languageCode: 'pt-BR', summary: 'Promo', topicType: 'STANDARD' }.to_json)).to have_been_requested.once
    expect(target.next_attempt_at).to be_within(5.seconds).of(2.minutes.from_now)
    expect(run(after: 3.minutes)).to have_attributes(status: 'publishing', step: 'confirming')

    shows('LIVE', searchUrl: permalink)
    expect(run(after: 3.minutes)).to have_attributes(status: 'published', permalink: permalink, error_kind: nil)
    expect(publication.reload).to be_published
    expect(sending).to have_been_requested.once
  end

  it 'counts as sent what Google goes on looking at' do
    sending = takes
    shows('PROCESSING')
    expect(run_to_the_end).to have_attributes(status: 'published', external_id: name)
    expect(sending).to have_been_requested.once
  end

  it 'says so when Google rejects it afterwards' do
    takes
    shows('REJECTED')
    run
    expect(run(after: 3.minutes)).to have_attributes(status: 'failed', error_kind: 'google_rejected')
    expect(publication.reload).to be_failed
  end

  it 'does not call it failed when Google stops answering after taking it' do
    sending = takes
    stub_request(:get, "https://mybusiness.googleapis.com/v4/#{name}").to_timeout
    expect(run_to_the_end).to have_attributes(status: 'unconfirmed', error_kind: 'unconfirmed')
    expect(sending).to have_been_requested.once
  end

  describe 'what goes to Google' do
    let(:media) { [create(:social_media_file, account: account, kind: 'video'), photo] }
    let(:google_post) { { action: 'shop', action_url: 'https://loja.test/novidade' } }

    before do
      allow(Social::Publishing::MediaUrl).to receive(:new) { |file, *| instance_double(Social::Publishing::MediaUrl, perform: "https://s3.test/#{file.id}") }
      shows('LIVE')
    end

    def sent_body
      body = nil
      stub_request(:post, posts).with { |request| body = JSON.parse(request.body) }.to_return_json(body: { name: name })
      run
      body
    end

    it 'takes the first photo and the button' do
      expect(sent_body).to include('media' => [{ 'mediaFormat' => 'PHOTO', 'sourceUrl' => "https://s3.test/#{photo.id}" }],
                                   'callToAction' => { 'actionType' => 'SHOP', 'url' => 'https://loja.test/novidade' })
    end

    context 'with the link that the other networks show as a card' do
      let(:media) { [] }
      let(:google_post) { {} }
      let(:link) { 'https://loja.test/novidade' }

      it 'becomes a button' do
        expect(sent_body['callToAction']).to eq('actionType' => 'LEARN_MORE', 'url' => link)
      end
    end

    context 'with a button to call' do
      let(:google_post) { { action: 'call', action_url: 'https://loja.test' } }

      it 'leaves the address out: it calls the number of the profile' do
        expect(sent_body['callToAction']).to eq('actionType' => 'CALL')
      end
    end

    context 'with an offer' do
      let(:google_post) do
        { topic: 'offer', title: 'Semana da casa', starts_at: '2027-01-02T09:00', ends_at: '2027-01-08T18:30', coupon: 'CASA10',
          terms: 'Uma por pessoa' }
      end

      it 'sends the dates as typed and the coupon, without a button' do
        expect(sent_body).to include(
          'topicType' => 'OFFER',
          'offer' => { 'couponCode' => 'CASA10', 'termsConditions' => 'Uma por pessoa' },
          'event' => { 'title' => 'Semana da casa',
                       'schedule' => { 'startDate' => { 'year' => 2027, 'month' => 1, 'day' => 2 }, 'startTime' => { 'hours' => 9, 'minutes' => 0 },
                                       'endDate' => { 'year' => 2027, 'month' => 1, 'day' => 8 }, 'endTime' => { 'hours' => 18, 'minutes' => 30 } } }
        ).and(satisfy { |body| !body.key?('callToAction') })
      end
    end
  end

  describe 'a photo that cannot be prepared' do
    let(:media) { [photo] }
    let!(:sending) { takes }

    before { shows('LIVE') }

    def storage(&)
      allow(Social::Publishing::MediaUrl).to receive(:new).and_return(address = instance_double(Social::Publishing::MediaUrl))
      allow(address).to receive(:perform, &)
    end

    it 'fails without sending anything when the file is gone' do
      photo.file.blob.service.delete(photo.file.blob.key)
      expect(run_to_the_end).to have_attributes(status: 'failed', error_kind: 'file_missing')
      expect(sending).not_to have_been_requested
    end

    it 'tries again when the storage fails, and sends it once' do
      answers = [-> { raise Errno::ECONNRESET }, -> { 'https://s3.test/1' }]
      storage { answers.shift.call }

      expect(run).to have_attributes(status: 'publishing', step: 'processing', attempts: 1)
      expect(sending).not_to have_been_requested
      expect(run_to_the_end).to be_published
      expect(sending).to have_been_requested.once
    end

    it 'fails, and is not left in doubt, when the storage never answers' do
      storage { raise Errno::ECONNRESET }
      expect(run_to_the_end).to have_attributes(status: 'failed', error_kind: 'media_fetch')
      expect(sending).not_to have_been_requested
    end
  end

  describe 'when the answer to the publishing is lost' do
    let!(:sending) { stub_request(:post, posts).to_timeout }

    it 'looks for the post among the last ones, and does not send again when it is there' do
      expect(run).to have_attributes(status: 'publishing', step: 'sending')
      older = { name: 'old', topicType: 'STANDARD', summary: 'Promo', createTime: 1.day.ago.iso8601 }
      other = { name: 'other', topicType: 'STANDARD', summary: 'Outra', createTime: Time.current.iso8601 }
      event = { name: 'event', topicType: 'EVENT', summary: 'Promo', event: { title: 'X' }, createTime: Time.current.iso8601 }
      lists(older, other, event, { name: name, topicType: 'STANDARD', summary: "Promo\n", createTime: Time.current.iso8601 })
      shows('LIVE')

      expect(run(after: 61.seconds)).to have_attributes(step: 'confirming', external_id: name)
      expect(run(after: 3.minutes)).to be_published
      expect(sending).to have_been_requested.once
    end

    it 'leaves it to the person when it is not there, and never sends again by itself' do
      lists
      expect(run_to_the_end).to have_attributes(status: 'unconfirmed', error_kind: 'unconfirmed')
      expect(sending).to have_been_requested.once
      expect { Social::Publishing::Start.new(publication.reload).again }.not_to(change { target.reload.status })
    end

    it 'does not take an error of Google for an answer' do
      sending = takes({ error: { status: 'INTERNAL' } }, status: 500)
      lists
      expect(run_to_the_end).to have_attributes(status: 'unconfirmed')
      expect(sending).to have_been_requested.once
    end

    it 'does not take an answer without the post for a post' do
      sending = takes({})
      lists
      expect(run_to_the_end).to have_attributes(status: 'unconfirmed')
      expect(sending).to have_been_requested.once
    end
  end

  describe 'what Google refuses' do
    it 'fails at once and keeps what Google said' do
      sending = takes({ error: { status: 'INVALID_ARGUMENT', message: 'Bad url' } }, status: 400)
      expect(run).to have_attributes(status: 'failed', error_kind: 'google_refused', error_detail: 'post_refused Bad url')
      expect(sending).to have_been_requested.once
    end

    it 'fails without permission to post in the profile' do
      takes({ error: { status: 'PERMISSION_DENIED' } }, status: 403)
      expect(run).to have_attributes(status: 'failed', error_kind: 'google_denied')
    end

    it 'waits and tries again when it asks to: nothing went out' do
      takes({ error: { status: 'RESOURCE_EXHAUSTED' } }, status: 429)
      expect(run).to have_attributes(status: 'publishing', step: 'processing', attempts: 1)

      takes
      shows('LIVE')
      run(after: 2.minutes)
      expect(run(after: 3.minutes)).to be_published
    end
  end

  describe 'the login' do
    it 'sends nothing when it expired, and marks it to connect again' do
      stub_request(:post, 'https://oauth2.googleapis.com/token').to_return_json(status: 400, body: { error: 'invalid_grant' })
      expect(run).to have_attributes(status: 'failed', error_kind: 'disconnected')
      expect(connection.reload.token_status).to eq('invalid')
      expect(a_request(:post, posts)).not_to have_been_made
    end

    it 'sends nothing from a profile that the login does not reach any more' do
      profile.update!(lost_at: Time.current)
      expect(run).to have_attributes(status: 'failed', error_kind: 'disconnected')
      expect(token).not_to have_been_requested
    end
  end

  it 'needs no module of Instagram nor Facebook, only an active account' do
    account.suspended!
    expect(run).to have_attributes(status: 'failed', error_kind: 'module_off')
  end

  it 'ends as failed when the profile is removed from the account' do
    profile.leave!
    Social::PublishDueJob.perform_now
    expect(publication.reload).to have_attributes(status: 'failed', targets: [])
  end
end
