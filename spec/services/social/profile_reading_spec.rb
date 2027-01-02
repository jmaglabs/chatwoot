require 'rails_helper'

# What is read from the networks every few hours. Made-up profiles: nothing here calls Meta.
RSpec.describe Social::ProfileReading do
  let(:account) { create(:account) }
  let(:channel) { create(:channel_instagram, account: account, auth_type: 'unified_login', instagram_id: 'ig-1', expires_at: nil) }
  let(:inbox) { channel.inbox }
  let(:page_channel) { create(:channel_facebook_page, account: account, page_id: 'page-1', inbox: create(:inbox, account: account)) }
  let(:page) { page_channel.inbox }
  let(:media_url) { "#{channel.base_uri}/ig-1/media" }

  before do
    stub_request(:post, %r{graph.facebook.com/.*/subscribed_apps}).to_return_json(body: { success: true })
    travel_to Time.zone.parse('2026-12-18T15:00:00Z')
  end

  def media(id, days_ago, **)
    { id: id, media_type: 'IMAGE', timestamp: days_ago.days.ago.iso8601, like_count: 7, comments_count: 0, ** }
  end

  def next_page(cursor)
    { next: 'url', cursors: { after: cursor } }
  end

  # One page of the posts of the profile: the first one, or the one a cursor asks for.
  def stub_media(*items, after: nil, paging: {}, status: 200, error: nil)
    body = error ? { error: error } : { data: items, paging: paging }
    stub_request(:get, media_url).with(query: hash_including({})) { |request| request.uri.query_values['after'] == after }
                                 .to_return_json(status: status, body: body)
  end

  def kept(of = inbox)
    of.instagram_posts.order(:external_id).pluck(:external_id, :like_count, :comments_count)
  end

  describe 'the posts of a profile of Instagram' do
    it 'are kept with the likes and the comments of now' do
      create(:instagram_post, inbox: inbox, external_id: 'm1', like_count: 2, comments_count: 0)
      stub_media(media('m1', 1, like_count: 9, comments_count: 3), media('m2', 2))

      described_class.new(inbox).perform

      expect(kept).to eq([['m1', 9, 3], ['m2', 7, 0]])
      expect(inbox.instagram_posts.find_by(external_id: 'm2')).to have_attributes(account_id: account.id, posted_at: 2.days.ago)
    end

    it 'are read page after page, as far back as the overview looks' do
      first = stub_media(media('m1', 1), media('m2', 100), paging: next_page('a'))
      second = stub_media(media('m3', 170), media('m4', 185), after: 'a', paging: next_page('b'))
      third = stub_media(media('m5', 190), media('m6', 200), after: 'b', paging: next_page('c'))
      fourth = stub_media(media('m7', 300), after: 'c')

      described_class.new(inbox).perform

      expect([first, second, third]).to all(have_been_requested.once)
      expect(fourth).not_to have_been_requested
      expect(kept.map(&:first)).to eq(%w[m1 m2 m3 m4 m5 m6])
    end

    it 'end where the profile ends' do
      stub_media(media('m1', 1), paging: next_page('a'))
      last = stub_media(media('m2', 2), after: 'a')

      described_class.new(inbox).perform

      expect(last).to have_been_requested.once
      expect(kept.map(&:first)).to eq(%w[m1 m2])
    end

    it 'stop at a number of pages for a profile that posts more than that' do
      stub_const("#{described_class}::PAGES", 2)
      stub_media(media('m1', 1), paging: next_page('a'))
      stub_media(media('m2', 1), after: 'a', paging: next_page('b'))
      third = stub_media(media('m3', 1), after: 'b')

      described_class.new(inbox).perform

      expect(third).not_to have_been_requested
      expect(kept.map(&:first)).to eq(%w[m1 m2])
    end

    it 'do not have their comments read for that: only the ones already read here, when their number changes' do
      read = create(:instagram_post, inbox: inbox, external_id: 'm1', comments_count: 2, comments_synced_at: 1.day.ago)
      create(:instagram_post, inbox: inbox, external_id: 'm2', comments_count: 2, comments_synced_at: 1.day.ago)
      create(:instagram_post, inbox: inbox, external_id: 'm3', comments_count: 0)
      stub_media(media('m1', 1, comments_count: 3), media('m2', 2, comments_count: 2), media('m3', 3, comments_count: 4),
                 media('m4', 4, comments_count: 5))

      described_class.new(inbox).perform

      expect(Instagram::ReadCommentsJob).to have_been_enqueued.once.with(read)
      expect(kept.map(&:last)).to eq([3, 2, 4, 5])
    end
  end

  describe 'the posts of a page of Facebook' do
    it 'are kept too, without the likes the page does not tell with them' do
      asked = stub_request(:get, "#{page_channel.base_uri}/page-1/posts").with(query: hash_including('limit' => '24')).to_return_json(
        body: { data: [{ id: 'page-1_9', message: 'Promo', created_time: 1.day.ago.iso8601, comments: { summary: { total_count: 4 } } }] }
      )

      described_class.new(page).perform

      expect(asked).to have_been_requested.once
      expect(kept(page)).to eq([['page-1_9', nil, 4]])
    end
  end

  describe 'when the network refuses' do
    it 'keeps what was read until then' do
      stub_media(media('m1', 1), paging: next_page('a'))
      stub_media(after: 'a', status: 400, error: { code: 4 })

      expect { described_class.new(inbox).perform }.not_to raise_error

      expect(kept.map(&:first)).to eq(['m1'])
      expect(channel.reload).not_to be_reauthorization_required
    end

    it 'leaves the inbox asking to be connected again when the login is no longer accepted' do
      stub_media(status: 400, error: { code: 190 })

      expect { described_class.new(inbox).perform }.not_to raise_error

      expect(channel.reload).to be_reauthorization_required
      expect(kept).to be_empty
    end

    it 'waits for the next reading when there is no answer' do
      stub_request(:get, media_url).with(query: hash_including({})).to_timeout

      expect { described_class.new(inbox).perform }.not_to raise_error

      expect(kept).to be_empty
    end
  end
end
