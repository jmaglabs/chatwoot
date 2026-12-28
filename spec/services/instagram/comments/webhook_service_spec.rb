require 'rails_helper'

RSpec.describe Instagram::Comments::WebhookService do
  let(:channel) { create(:channel_instagram, auth_type: 'unified_login', instagram_id: 'ig-1', provider_name: 'minhaloja', expires_at: nil) }
  let(:inbox) { channel.inbox }
  let(:api) { "#{channel.base_uri}/" }
  let(:time) { Time.zone.parse('2026-12-28 12:00:00').to_i }
  let(:value) { { from: { id: 'person-1', username: 'maria' }, id: 'c1', text: 'Quero!', media: { id: 'm1', media_product_type: 'FEED' } } }

  before do
    stub_request(:get, "#{api}m1").with(query: hash_including({}))
                                  .to_return_json(body: { id: 'm1', caption: 'Promo', media_type: 'IMAGE', media_url: 'https://cdn.test/1.jpg' })
  end

  def entries(*values, field: 'comments')
    [{ id: 'ig-1', time: time, changes: values.map { |item| { field: field, value: item } } }]
  end

  def receive_webhook(*values, **)
    Webhooks::InstagramEventsJob.perform_now(entries(*values, **))
  end

  it 'keeps the comment with its post and tells the page' do
    admin = create(:user, account: inbox.account, role: :administrator)

    expect { receive_webhook(value) }.to have_enqueued_job(ActionCableBroadcastJob)
      .with([admin.pubsub_token], 'instagram_comments.updated', hash_including(inbox_id: inbox.id))

    comment = inbox.instagram_comments.sole
    expect(comment).to have_attributes(external_id: 'c1', username: 'maria', text: 'Quero!', from_me: false, live: false,
                                       commented_at: Time.zone.at(time))
    expect(comment).to be_awaiting_reply
    expect(comment.instagram_post).to have_attributes(external_id: 'm1', caption: 'Promo', thumbnail_url: 'https://cdn.test/1.jpg', comments_count: 1)
  end

  it 'keeps the ad of a comment made on an ad' do
    receive_webhook(value.deep_merge(media: { ad_id: 'ad-1', ad_title: 'Promoção de julho' }))
    comment = inbox.instagram_comments.sole
    expect(comment).to have_attributes(ad_external_id: 'ad-1', ad_title: 'Promoção de julho')
    expect(InstagramCommentPresenter.new(comment).payload).to include(ad: { title: 'Promoção de julho' })

    receive_webhook(value.merge(id: 'c2'))
    expect(InstagramCommentPresenter.new(inbox.instagram_comments.find_by!(external_id: 'c2')).payload).to include(ad: nil)
  end

  it 'keeps a comment told twice only once' do
    2.times { receive_webhook(value) }

    expect(inbox.instagram_comments.count).to eq(1)
    expect(inbox.instagram_posts.sole.comments_count).to eq(1)
  end

  it 'does not count again the comment that came in the count of a post read just now' do
    stub_request(:get, "#{api}m1").with(query: hash_including({})).to_return_json(body: { id: 'm1', comments_count: 7 })

    receive_webhook(value)
    expect(inbox.instagram_posts.sole.comments_count).to eq(7)

    receive_webhook(value.merge(id: 'c2'))
    expect(inbox.instagram_posts.sole.comments_count).to eq(8)
  end

  it 'answers nothing and creates no conversation' do
    receive_webhook(value)

    expect(a_request(:post, /graph\.facebook\.com/)).not_to have_been_made
    expect(inbox.conversations).to be_empty
  end

  it 'has the comment answered when there is an automation turned on, also when a reading of the post brought it first' do
    automation = create(:instagram_comment_automation, inbox: inbox, enabled_at: nil)
    expect { receive_webhook(value) }.not_to have_enqueued_job(Instagram::CommentAutomationJob)

    automation.update!(enabled_at: 1.year.ago)
    expect { receive_webhook(value) }.to have_enqueued_job(Instagram::CommentAutomationJob).with(inbox.instagram_comments.sole)
  end

  it 'takes a comment of the account itself as an answer, not as something to answer' do
    receive_webhook(value)
    reply = { from: { id: 'other-scoped-id', username: 'MinhaLoja' }, id: 'c2', parent_id: 'c1', text: 'Oi!', media: { id: 'm1' } }
    receive_webhook(reply)

    expect(inbox.instagram_comments.find_by(external_id: 'c2')).to have_attributes(from_me: true, parent_external_id: 'c1')
    expect(inbox.instagram_comments.awaiting_reply).to be_empty
  end

  it 'brings the comment a reply answers when it is not here yet' do
    stub_request(:get, "#{api}c0").with(query: hash_including({}))
                                  .to_return_json(body: { id: 'c0', text: 'Primeiro', username: 'ana', timestamp: '2026-12-01T10:00:00+0000' })

    receive_webhook(value.merge(parent_id: 'c0'))

    expect(inbox.instagram_comments.top_level.sole).to have_attributes(external_id: 'c0', text: 'Primeiro', last_activity_at: Time.zone.at(time))
  end

  it 'still shows a reply whose parent Instagram does not give' do
    stub_request(:get, "#{api}c0").with(query: hash_including({})).to_return_json(status: 400, body: { error: { code: 100, error_subcode: 33 } })

    receive_webhook(value.merge(parent_id: 'c0'))

    expect(inbox.instagram_comments.top_level.sole.external_id).to eq('c1')
  end

  it 'starts the thread at the answered comment when the one above it cannot be read' do
    parent = { id: 'c0', parent_id: 'c-1', text: 'Tem azul?', username: 'ana', timestamp: '2026-12-01T10:00:00+0000' }
    stub_request(:get, "#{api}c0").with(query: hash_including({})).to_return_json(body: parent)
    stub_request(:get, "#{api}c-1").with(query: hash_including({})).to_timeout

    receive_webhook(value.merge(parent_id: 'c0'))

    expect(inbox.instagram_comments.top_level.sole.external_id).to eq('c0')
    expect(inbox.instagram_comments.find_by!(external_id: 'c1').parent_external_id).to eq('c0')
  end

  it 'keeps the comment when the post cannot be read' do
    stub_request(:get, "#{api}m1").with(query: hash_including({})).to_timeout

    receive_webhook(value)

    expect(inbox.instagram_comments.sole.instagram_post).to have_attributes(external_id: 'm1', product_type: 'FEED', caption: nil)
  end

  it 'marks what was said on a live' do
    receive_webhook(value.except(:id).merge(comment_id: 'c9'), field: 'live_comments')

    expect(inbox.instagram_comments.sole).to have_attributes(external_id: 'c9', live: true, repliable?: false)
  end

  it 'keeps the mark of the live when the same comment is told again as a common one' do
    receive_webhook(value, field: 'live_comments')
    receive_webhook(value)

    expect(inbox.instagram_comments.sole.live).to be(true)
  end

  it 'does not bring back a comment deleted here' do
    receive_webhook(value)
    inbox.instagram_comments.sole.update!(deleted_at: Time.current, text: nil)
    receive_webhook(value)

    expect(inbox.instagram_comments.sole.text).to be_nil
  end

  it 'does not leave waiting a reply told after its comment was deleted here' do
    receive_webhook(value)
    inbox.instagram_comments.sole.update!(deleted_at: Time.current, text: nil)
    receive_webhook(value.merge(id: 'c2', parent_id: 'c1', text: 'Oi?'))

    expect(inbox.instagram_comments.find_by(external_id: 'c2')).to have_attributes(text: nil, deleted_at: be_present)
    expect(inbox.instagram_comments.awaiting_reply).to be_empty
    expect(inbox.instagram_posts.sole.comments_count).to eq(1)
  end

  it 'ignores accounts that are not connected or have the module off' do
    allow(AccountModules).to receive(:enabled?).and_call_original
    allow(AccountModules).to receive(:enabled?).with(channel.account, 'channel_instagram').and_return(false)

    expect { receive_webhook(value) }.not_to change(InstagramComment, :count)
    expect { Webhooks::InstagramEventsJob.perform_now([entries(value).first.merge(id: 'unknown')]) }.not_to change(InstagramComment, :count)
  end
end
