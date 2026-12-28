require 'rails_helper'

# The stories go through the same steps as the posts (runner_spec.rb), with other calls.
RSpec.describe Social::Publishing::Runner do
  let(:account) { create(:account) }
  let(:photo) { create(:social_media_file, account: account) }
  let(:video) { create(:social_media_file, account: account, kind: 'video') }
  let(:media) { [photo] }
  let(:publication) { create(:social_publication, :story, account: account, mentions: ['loja'], inboxes: [inbox], media: media) }
  let(:target) { publication.targets.sole }

  before do
    stub_request(:post, %r{graph.facebook.com/.*/subscribed_apps}).to_return_json(body: { success: true })
    allow(Social::Publishing::MediaUrl).to receive(:new) { |file, *| instance_double(Social::Publishing::MediaUrl, perform: "https://s3.test/#{file.id}") }
    Social::Publishing::Start.new(publication).now
  end

  def stub_graph(method, path, body = {}, status: 200)
    stub_request(method, "#{inbox.channel.base_uri}/#{path}").with(query: hash_including({})).to_return_json(body: body, status: status)
  end

  # A definitive refusal, and one that asks to try later. The network also gives them for what is already out.
  refusals = [{ code: 100 }, { code: 9007, error_subcode: 2_207_006 }]

  def expect_no_other_story
    expect(target).to have_attributes(status: 'unconfirmed', error_kind: 'unconfirmed')
    expect { Social::Publishing::Start.new(publication.reload).again }.not_to(change { target.reload.status })
  end

  def run(after: 0.seconds)
    travel(after) if after.positive?
    described_class.new(target.reload).perform
    target.reload
  end

  def run_to_the_end
    20.times { target.reload.publishing? ? run(after: 16.minutes) : break }
    target
  end

  describe 'Instagram' do
    let(:inbox) { create(:channel_instagram, account: account, auth_type: 'unified_login', instagram_id: 'ig-1', expires_at: nil).inbox }

    before do
      stub_graph(:post, 'ig-1/media', { id: 'c1' })
      stub_graph(:get, 'c1', { status_code: 'FINISHED' })
      stub_graph(:post, 'ig-1/media_publish', { id: 'm1' })
      stub_graph(:get, 'm1', { id: 'm1', permalink: 'https://instagram.com/stories/loja/1' })
    end

    it 'sends the photo with the people it mentions, and does not count it as a post' do
      expect(run).to have_attributes(status: 'published', external_id: 'm1', permalink: 'https://instagram.com/stories/loja/1')
      expect(publication.reload).to be_published
      expect(inbox.instagram_posts).to be_empty
      expect(a_request(:post, %r{ig-1/media$}).with(
               body: { media_type: 'STORIES', image_url: "https://s3.test/#{photo.id}", user_tags: [{ username: 'loja' }] }.to_json
             )).to have_been_made.once
    end

    it 'does not send again when the answer was lost and it is out' do
      sending = stub_request(:post, "#{inbox.channel.base_uri}/ig-1/media_publish").to_timeout
      run
      stub_graph(:get, 'c1', { status_code: 'PUBLISHED' })
      stub_graph(:get, 'ig-1/media', { data: [] })

      expect(run(after: 61.seconds)).to have_attributes(status: 'published', external_id: nil)
      expect(sending).to have_been_requested.once
    end

    refusals.each do |error|
      it "does not take a refusal after a lost answer for a story that is not out (#{error})" do
        stub_request(:post, "#{inbox.channel.base_uri}/ig-1/media_publish").to_timeout
        run
        stub_graph(:post, 'ig-1/media_publish', { error: { message: 'No', **error } }, status: 400)
        run_to_the_end

        expect_no_other_story
        expect(a_request(:post, %r{ig-1/media$})).to have_been_made.once
      end
    end

    context 'with a video' do
      let(:media) { [video] }

      it 'sends it as a story too' do
        expect(run).to be_published
        expect(a_request(:post, %r{ig-1/media$}).with(body: hash_including(media_type: 'STORIES', video_url: "https://s3.test/#{video.id}")))
          .to have_been_made.once
      end
    end
  end

  describe 'Facebook' do
    let(:inbox) { create(:channel_facebook_page, account: account, page_id: 'page-1', inbox: create(:inbox, account: account)).inbox }
    let!(:sending) { stub_graph(:post, 'page-1/photo_stories', { success: true, post_id: 77 }) }

    before do
      stub_graph(:post, 'page-1/photos', { id: 'f1' })
      stub_graph(:get, 'page-1/stories', { data: [{ post_id: '77', media_id: 'f1', url: 'https://facebook.com/stories/77' }] })
    end

    it 'sends the photo hidden and then the story' do
      expect(run).to have_attributes(status: 'published', external_id: '77', permalink: 'https://facebook.com/stories/77')
      expect(a_request(:post, /photos$/).with(body: { url: "https://s3.test/#{photo.id}", published: false }.to_json)).to have_been_made.once
      expect(a_request(:post, /photo_stories$/).with(body: { photo_id: 'f1' }.to_json)).to have_been_made.once
    end

    context 'when the answer is lost' do
      let!(:sending) { stub_request(:post, "#{inbox.channel.base_uri}/page-1/photo_stories").to_timeout }

      it 'finds the story of the photo on the page' do
        run
        expect(run(after: 61.seconds)).to have_attributes(status: 'published', external_id: '77')
        expect(sending).to have_been_requested.once
      end

      it 'leaves it to the person when it is not there' do
        stub_graph(:get, 'page-1/stories', { data: [{ post_id: '70', media_id: 'other' }] })
        run
        expect(run_to_the_end).to have_attributes(status: 'unconfirmed')
        expect(sending).to have_been_requested.once
      end
    end

    context 'with a video' do
      let(:media) { [video] }
      let(:upload) { 'https://rupload.facebook.com/video-upload/v27.0/v1' }

      before do
        stub_graph(:post, 'page-1/video_stories', { video_id: 'v1', upload_url: upload, success: true, post_id: '78' })
        stub_request(:post, upload).to_return_json(body: { success: true })
        phases('complete', 'not_started')
      end

      def phases(uploading, publishing, video_status: 'processing')
        status = { video_status: video_status, uploading_phase: { status: uploading }, publishing_phase: { status: publishing } }
        stub_graph(:get, 'v1', { status: status })
      end

      it 'hands the video over, publishes it and waits for the page to show it' do
        phases('in_progress', 'not_started')
        expect(run).to have_attributes(status: 'publishing', step: 'processing', child_ids: ['v1'])
        expect(a_request(:post, upload).with(headers: { 'file_url' => "https://s3.test/#{video.id}",
                                                        'Authorization' => "OAuth #{inbox.channel.access_token}" })).to have_been_made.once

        phases('complete', 'not_started')
        expect(run(after: 31.seconds)).to have_attributes(status: 'publishing', step: 'confirming', external_id: '78')
        phases('complete', 'complete', video_status: 'ready')
        expect(run(after: 31.seconds)).to be_published
        expect(a_request(:post, /video_stories$/).with(body: { upload_phase: 'finish', video_id: 'v1' }.to_json)).to have_been_made.once
        expect(a_request(:post, upload)).to have_been_made.once
      end

      refusals.each do |error|
        it "does not take a refusal after a lost answer for a story that is not out (#{error})" do
          finishing = stub_request(:post, "#{inbox.channel.base_uri}/page-1/video_stories").with(body: hash_including(upload_phase: 'finish'))
          finishing.to_timeout
          expect(run).to have_attributes(status: 'publishing', step: 'sending')
          finishing.to_return_json(body: { error: { message: 'No', **error } }, status: 400)
          run_to_the_end

          expect_no_other_story
          expect(a_request(:post, upload)).to have_been_made.once
        end

        it "finds the story that was out all along (#{error})" do
          finishing = stub_request(:post, "#{inbox.channel.base_uri}/page-1/video_stories").with(body: hash_including(upload_phase: 'finish'))
          finishing.to_timeout
          run
          finishing.to_return_json(body: { error: { message: 'No', **error } }, status: 400)
          run(after: 61.seconds)
          phases('complete', 'complete', video_status: 'ready')
          expect(run_to_the_end).to be_published
        end
      end

      it 'says when the page refuses the video' do
        phases('complete', 'not_started', video_status: 'error')
        expect(run).to have_attributes(status: 'failed', error_kind: 'video_refused')
      end

      it 'does not give the token to another address' do
        stub_graph(:post, 'page-1/video_stories', { video_id: 'v1', upload_url: 'https://elsewhere.test/v1' })
        expect(run).to be_failed
        expect(a_request(:any, /elsewhere/)).not_to have_been_made
      end
    end
  end
end
