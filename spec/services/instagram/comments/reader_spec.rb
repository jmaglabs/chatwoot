require 'rails_helper'

RSpec.describe Instagram::Comments::Reader do
  subject(:reader) { described_class.new(inbox: inbox) }

  let(:channel) { create(:channel_instagram, auth_type: 'unified_login', instagram_id: 'ig-1', provider_name: 'minhaloja', expires_at: nil) }
  let(:inbox) { channel.inbox }
  let(:media) { { id: 'm1', media_type: 'VIDEO', media_product_type: 'REELS', thumbnail_url: 'https://cdn.test/t.jpg', timestamp: 1.day.ago.iso8601 } }

  def stub_media(*items, paging: {})
    stub_request(:get, "#{channel.base_uri}/ig-1/media").with(query: hash_including({}), headers: { 'Authorization' => /\ABearer / })
                                                        .to_return_json(body: { data: items, paging: paging })
  end

  it 'reads the posts, gives the next cursor and reads the new comments in the background' do
    stub_media(media.merge(comments_count: 2), media.merge(id: 'm2', comments_count: 0), paging: { next: 'url', cursors: { after: 'abc' } })

    posts, after = reader.posts

    expect(after).to eq('abc')
    expect(posts.first).to have_attributes(external_id: 'm1', product_type: 'REELS', thumbnail_url: 'https://cdn.test/t.jpg')
    expect(Instagram::ReadCommentsJob).to have_been_enqueued.once.with(posts.first)
  end

  it 'does not read again the comments of a post that did not change' do
    create(:instagram_post, inbox: inbox, external_id: 'm1', comments_count: 2, comments_synced_at: 1.hour.ago)
    stub_media(media.merge(comments_count: 2))

    expect { reader.posts }.not_to have_enqueued_job(Instagram::ReadCommentsJob)
    expect(inbox.instagram_posts.count).to eq(1)
  end

  it 'may leave the comments nobody read yet to who opens the post, reading again only the ones already read' do
    read = create(:instagram_post, inbox: inbox, external_id: 'm1', comments_count: 2, comments_synced_at: 1.hour.ago)
    stub_media(media.merge(comments_count: 3), media.merge(id: 'm2', comments_count: 5))

    posts, = reader.posts(follow: false)

    expect(posts.map(&:comments_count)).to eq([3, 5])
    expect(Instagram::ReadCommentsJob).to have_been_enqueued.once.with(read)
    expect(inbox.instagram_posts.find_by(external_id: 'm2').comments_synced_at).to be_nil
  end

  it 'reads the threads and knows which ones the account already answered' do
    post = create(:instagram_post, inbox: inbox, external_id: 'm1')
    old_question = { id: 'c1', text: 'Tem azul?', username: 'ana', timestamp: '2026-12-20T10:00:00+0000', hidden: false, like_count: 3,
                     replies: { data: [{ id: 'r2', text: 'E verde?', username: 'ana', timestamp: '2026-12-20T12:00:00+0000' },
                                       { id: 'r1', text: 'Tem!', username: 'minhaloja', timestamp: '2026-12-20T11:00:00+0000' }] } }
    hidden = { id: 'c2', text: 'spam', username: 'bot', timestamp: '2026-12-21T10:00:00+0000', hidden: true }
    stub_request(:get, "#{channel.base_uri}/m1/comments").with(query: hash_including({})).to_return_json(body: { data: [old_question, hidden] })

    2.times { expect(reader.comments(post)).to be_nil }

    expect(post.comments.count).to eq(4)
    expect(post.comments.awaiting_reply.pluck(:external_id)).to eq(['r2'])
    expect(post.comments.find_by(external_id: 'c1')).to have_attributes(like_count: 3, last_activity_at: Time.zone.parse('2026-12-20T12:00:00Z'))
    expect(post.reload.comments_synced_at).to be_present
  end

  it 'asks to connect the inbox again when the token is no longer accepted' do
    stub_request(:get, "#{channel.base_uri}/ig-1/media").with(query: hash_including({})).to_return_json(status: 400, body: { error: { code: 190 } })

    expect { reader.posts }.to raise_error(Instagram::GraphClient::Error) { |error| expect(error.kind).to eq(:disconnected) }
    expect(channel.reload).to be_reauthorization_required
  end
end
