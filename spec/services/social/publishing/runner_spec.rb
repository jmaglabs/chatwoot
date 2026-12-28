require 'rails_helper'

# What must never happen here is the same post going out twice.
RSpec.describe Social::Publishing::Runner do
  let(:account) { create(:account) }
  let(:channel) { create(:channel_instagram, account: account, auth_type: 'unified_login', instagram_id: 'ig-1', expires_at: nil) }
  let(:page) { create(:channel_facebook_page, account: account, page_id: 'page-1', inbox: create(:inbox, account: account)) }
  let(:photo) { create(:social_media_file, account: account, width: 1080, height: 1080) }
  let(:video) { create(:social_media_file, account: account, kind: 'video') }
  let(:media) { [photo] }
  let(:inbox) { channel.inbox }
  let(:publication) { create(:social_publication, account: account, caption: 'Promo', inboxes: [inbox], media: media) }
  let(:target) { publication.targets.sole }

  before do
    stub_request(:post, %r{graph.facebook.com/.*/subscribed_apps}).to_return_json(body: { success: true })
    allow(Social::Publishing::MediaUrl).to receive(:new) { |file, *| instance_double(Social::Publishing::MediaUrl, perform: "https://s3.test/#{file.id}") }
    Social::Publishing::Start.new(publication).now
  end

  def stub_graph(method, path, body = {}, status: 200)
    stub_request(method, "#{inbox.channel.base_uri}/#{path}").with(query: hash_including({})).to_return_json(status: status, body: body)
  end

  def run(after: 0.seconds)
    travel(after) if after.positive?
    described_class.new(target.reload).perform
    target.reload
  end

  # Until there is nothing scheduled any more.
  def run_to_the_end
    20.times { target.reload.publishing? ? run(after: 16.minutes) : break }
    target
  end

  def created(id)
    { status: 200, body: { id: id }.to_json, headers: { 'Content-Type' => 'application/json' } }
  end

  def sent_file(**attributes)
    a_request(:post, /media$/).with(body: hash_including(attributes))
  end

  def container(status, id: 'c1')
    stub_graph(:get, id, { status_code: status })
  end

  describe 'Instagram' do
    let(:published) { { id: 'm1', caption: 'Promo', permalink: 'https://instagram.com/p/1', timestamp: Time.current.iso8601 } }

    before do
      stub_graph(:post, 'ig-1/media', { id: 'c1' })
      container('FINISHED')
      stub_graph(:get, 'm1', published)
      stub_graph(:get, 'ig-1/media', { data: [] })
    end

    it 'publishes a photo and brings the post here, with its address' do
      sending = stub_graph(:post, 'ig-1/media_publish', { id: 'm1' }).with(body: { creation_id: 'c1' }.to_json)

      expect(run).to have_attributes(status: 'published', external_id: 'm1', permalink: 'https://instagram.com/p/1', lock_token: nil, error_kind: nil)
      expect(publication.reload).to be_published
      expect(a_request(:post, /media$/).with(body: { image_url: "https://s3.test/#{photo.id}", caption: 'Promo' }.to_json)).to have_been_made.once
      expect(inbox.instagram_posts.sole).to have_attributes(external_id: 'm1', permalink: 'https://instagram.com/p/1')
      run
      expect(sending).to have_been_requested.once
    end

    it 'comes back later while Instagram works on the file, without sending the file again' do
      container('IN_PROGRESS')
      expect(run).to have_attributes(status: 'publishing', container_id: 'c1', locked_until: nil)
      expect(target.next_attempt_at).to be_within(5.seconds).of(30.seconds.from_now)
      expect(Social::PublishTargetJob).to have_been_enqueued.with(target).at(be_within(1.second).of(target.next_attempt_at))

      run
      stub_graph(:post, 'ig-1/media_publish', { id: 'm1' })
      container('FINISHED')
      expect(run(after: 31.seconds)).to be_published
      expect(a_request(:post, /media$/)).to have_been_made.once
    end

    it 'gives up on a file that never gets ready' do
      container('IN_PROGRESS')
      expect(run_to_the_end).to have_attributes(status: 'failed', error_kind: 'slow')
      expect(a_request(:post, /media_publish/)).not_to have_been_made
    end

    context 'with a carousel' do
      let(:media) { [photo, video] }

      it 'sends each file and then the carousel, going on from where it stopped' do
        stub_request(:post, "#{channel.base_uri}/ig-1/media").to_return(created('p1'), { status: 500 }, created('v1'), created('c1'))
        container('FINISHED', id: 'p1')
        container('FINISHED', id: 'v1')
        stub_graph(:post, 'ig-1/media_publish', { id: 'm1' })

        expect(run).to have_attributes(status: 'publishing', child_ids: ['p1'], attempts: 1)
        expect(run(after: 2.minutes)).to have_attributes(status: 'published', child_ids: %w[p1 v1], container_id: 'c1')
        expect(sent_file(image_url: "https://s3.test/#{photo.id}", is_carousel_item: true)).to have_been_made.once
        expect(sent_file(media_type: 'VIDEO', video_url: "https://s3.test/#{video.id}")).to have_been_made.twice
        expect(a_request(:post, /media$/).with(body: { media_type: 'CAROUSEL', children: 'p1,v1', caption: 'Promo' }.to_json)).to have_been_made.once
      end
    end

    describe 'when the answer to the publishing is lost' do
      let!(:sending) { stub_request(:post, "#{channel.base_uri}/ig-1/media_publish").to_timeout }

      it 'asks whether it went out, and does not send again when it did' do
        expect(run).to have_attributes(status: 'publishing', step: 'sending')
        container('PUBLISHED')
        stub_graph(:get, 'ig-1/media', { data: [published] })

        expect(run(after: 61.seconds)).to have_attributes(status: 'published', external_id: 'm1')
        expect(sending).to have_been_requested.once
      end

      it 'sends the same container again when it surely did not' do
        run
        stub_graph(:post, 'ig-1/media_publish', { id: 'm1' })

        expect(run(after: 61.seconds)).to be_published
        expect(a_request(:post, /media_publish/).with(body: { creation_id: 'c1' }.to_json)).to have_been_made.twice
        expect(a_request(:post, /media$/)).to have_been_made.once
      end

      # Instagram also refuses to publish what is already out.
      [100, 4].each do |code|
        it "does not take a refusal (code #{code}) for a post that is not out" do
          run
          refused = stub_graph(:post, 'ig-1/media_publish', { error: { code: code, message: 'No' } }, status: 400)
          expect(run(after: 61.seconds)).to have_attributes(status: 'publishing', step: 'sending')
          expect(refused).to have_been_requested.twice

          container('PUBLISHED')
          stub_graph(:get, 'ig-1/media', { data: [published] })
          expect(run(after: 16.minutes)).to have_attributes(status: 'published', external_id: 'm1')
          expect(refused).to have_been_requested.twice
        end

        it "leaves it to the person when Instagram keeps refusing (code #{code})" do
          run
          stub_graph(:post, 'ig-1/media_publish', { error: { code: code, message: 'No' } }, status: 400)

          expect(run_to_the_end).to have_attributes(status: 'unconfirmed', error_kind: 'unconfirmed')
          expect(a_request(:post, /media_publish/).with(body: { creation_id: 'c1' }.to_json)).to have_been_made.times(4)
          expect(a_request(:post, /media$/)).to have_been_made.once
          expect { Social::Publishing::Start.new(publication.reload).again }.not_to(change { target.reload.status })
        end
      end

      it 'leaves it to the person when nobody can tell' do
        run
        stub_request(:get, /c1/).to_timeout

        expect { run_to_the_end }.to have_enqueued_mail(AdministratorNotifications::SocialMailer, :publication_failed).once
        expect(target).to have_attributes(status: 'unconfirmed', error_kind: 'unconfirmed')
        expect(publication.reload).to be_failed
        expect(sending).to have_been_requested.once
      end

      it 'asks first too after a restart in the middle of it' do
        run
        target.update!(lock_token: SecureRandom.uuid, locked_until: 5.minutes.from_now)
        run(after: 2.minutes)
        expect(a_request(:get, /c1/)).to have_been_made.once

        container('PUBLISHED')
        expect(run(after: 4.minutes)).to be_published
        expect(sending).to have_been_requested.once
      end
    end

    it 'does not publish what is already out' do
      container('PUBLISHED')
      stub_graph(:get, 'ig-1/media', { data: [published] })

      expect(run).to have_attributes(status: 'published', external_id: 'm1')
      expect(a_request(:post, /media_publish/)).not_to have_been_made
    end

    it 'says why Instagram refused, without trying again' do
      stub_graph(:post, 'ig-1/media_publish', { error: { code: 9, error_subcode: 2_207_042, message: 'Limit' } }, status: 403)

      expect(run).to have_attributes(status: 'failed', error_kind: 'daily_limit', error_detail: include('Limit'))
      expect(publication.reload).to be_failed
    end

    it 'tries again, a few times, what may pass' do
      stub_graph(:post, 'ig-1/media', { error: { code: 4, message: 'Too many calls' } }, status: 400)

      expect(run).to have_attributes(status: 'publishing', attempts: 1)
      expect(run_to_the_end).to have_attributes(status: 'failed', error_kind: 'busy')
      expect(a_request(:post, /media$/)).to have_been_made.times(4)
    end

    it 'starts the file over when Instagram could not use it' do
      stub_graph(:get, 'c1', { status_code: 'ERROR', status: 'Error: Media upload has failed with error code 2207026' })

      expect(run).to have_attributes(status: 'failed', error_kind: 'video_refused', container_id: nil)
    end

    it 'does nothing while someone else has it' do
      target.update!(lock_token: SecureRandom.uuid, locked_until: 1.minute.from_now)
      run
      expect(a_request(:any, /ig-1/)).not_to have_been_made
    end

    it 'stops when it lost the lock on the way' do
      stub_request(:post, "#{channel.base_uri}/ig-1/media").to_return do
        target.class.find(target.id).update!(lock_token: SecureRandom.uuid)
        created('c1')
      end

      expect(run).to be_publishing
      expect(a_request(:post, /media_publish/)).not_to have_been_made
    end

    it 'does not post for an account that lost the module or was suspended' do
      account.suspended!
      expect(run).to have_attributes(status: 'failed', error_kind: 'module_off')
    end

    it 'tells the unexpected apart, and does not hold the post' do
      allow(Social::Publishing::MediaUrl).to receive(:new).and_raise(NoMethodError)
      expect(run).to have_attributes(status: 'failed', error_kind: 'unknown', error_detail: 'NoMethodError')
    end
  end

  describe 'Facebook' do
    let(:inbox) { page.inbox }
    let(:found) { { id: 'page-1_9', message: 'Promo', permalink_url: 'https://facebook.com/9', created_time: Time.current.iso8601 } }

    before do
      stub_graph(:post, 'page-1/photos', { id: 'p1' })
      stub_graph(:get, 'page-1_9', found)
      stub_graph(:get, 'page-1/posts', { data: [] })
    end

    it 'sends the photos hidden and then the post with them' do
      stub_graph(:post, 'page-1/feed', { id: 'page-1_9' })

      expect(run).to have_attributes(status: 'published', external_id: 'page-1_9', permalink: 'https://facebook.com/9')
      expect(a_request(:post, /photos$/).with(body: { url: "https://s3.test/#{photo.id}", published: false }.to_json)).to have_been_made.once
      expect(a_request(:post, /feed$/).with(body: { message: 'Promo', attached_media: [{ media_fbid: 'p1' }] }.to_json)).to have_been_made.once
    end

    it 'finds the post by its text after a lost answer, and never sends it again' do
      sending = stub_request(:post, "#{page.base_uri}/page-1/feed").to_timeout
      run
      old = found.merge(id: 'page-1_1', created_time: 1.day.ago.iso8601)
      stub_graph(:get, 'page-1/posts', { data: [old] })
      expect(run(after: 61.seconds)).to be_publishing

      stub_graph(:get, 'page-1/posts', { data: [found, old] })
      expect(run(after: 61.seconds)).to have_attributes(status: 'published', external_id: 'page-1_9')
      expect(sending).to have_been_requested.once
    end

    it 'leaves it to the person when the post is not found' do
      sending = stub_graph(:post, 'page-1/feed', { error: { code: 1, message: 'Unknown' } }, status: 500)

      expect(run).to be_publishing
      expect(run_to_the_end).to be_unconfirmed
      expect(sending).to have_been_requested.once
    end

    context 'with a video' do
      let(:media) { [video] }

      before do
        stub_graph(:post, 'page-1/videos', { id: 'v1' })
        stub_graph(:get, 'page-1/posts', { data: [found] })
      end

      it 'waits for Facebook to work on it' do
        stub_graph(:get, 'v1', { status: { video_status: 'processing' } })
        expect(run).to have_attributes(status: 'publishing', step: 'confirming', external_id: 'v1')
        expect(run(after: 31.seconds)).to be_publishing

        stub_graph(:get, 'v1', { status: { video_status: 'ready' } })
        expect(run(after: 31.seconds)).to have_attributes(status: 'published', permalink: 'https://facebook.com/9')
        expect(a_request(:post, /videos$/)).to have_been_made.once
      end

      it 'tells when Facebook could not use it, and when it never said' do
        stub_graph(:get, 'v1', { status: { video_status: 'error' } })
        run
        expect(run(after: 31.seconds)).to have_attributes(status: 'failed', error_kind: 'video_refused')

        target.update!(status: 'publishing', step: 'confirming', step_at: 31.minutes.ago)
        stub_request(:get, /v1/).to_timeout
        expect(run).to be_unconfirmed
      end
    end

    context 'with a link' do
      let(:media) { [] }
      let(:publication) { create(:social_publication, account: account, caption: nil, link: 'https://uucab.com.br', inboxes: [inbox]) }

      it 'sends only the link' do
        stub_graph(:post, 'page-1/feed', { id: 'page-1_9' })
        expect(run).to be_published
        expect(a_request(:post, /feed$/).with(body: { link: 'https://uucab.com.br' }.to_json)).to have_been_made
      end
    end
  end
end
