require 'rails_helper'

RSpec.describe Webhooks::FacebookFeedJob do
  let(:account) { create(:account) }
  let(:channel) do
    stub_request(:post, %r{graph.facebook.com/.*/subscribed_apps}).to_return_json(body: { success: true })
    create(:channel_facebook_page, page_id: 'page-1', account: account, inbox: create(:inbox, account: account))
  end
  let!(:inbox) { channel.inbox }
  let(:api) { "#{channel.base_uri}/" }
  let(:time) { Time.zone.parse('2026-12-28 12:00:00').to_i }
  let(:value) do
    { item: 'comment', verb: 'add', post_id: 'page-1_9', parent_id: 'page-1_9', comment_id: '9_1', message: 'Quero!',
      from: { id: 'person-1', name: 'Maria Silva' }, created_time: time }
  end

  before do
    stub_const('Channel::FacebookPage::READS_COMMENTS', true)
    stub_request(:get, "#{api}page-1_9").with(query: hash_including({})).to_return_json(body: { id: 'page-1_9', message: 'Promo' })
  end

  def receive_webhook(**changes)
    described_class.perform_now({ id: 'page-1', time: time + 5, changes: [{ field: 'feed', value: value.merge(changes) }] })
  end

  def comments
    inbox.instagram_comments
  end

  it 'keeps and answers nothing while the comments of the pages are off' do
    stub_const('Channel::FacebookPage::READS_COMMENTS', false)
    create(:instagram_comment_automation, inbox: inbox, enabled_at: 1.year.ago)

    expect { receive_webhook }.not_to have_enqueued_job(Instagram::CommentAutomationJob)
    expect(comments).to be_empty
    expect(a_request(:any, /graph.facebook.com.*page-1_9/)).not_to have_been_made
  end

  it 'keeps the comment with its post, answers nothing and tells the page' do
    admin = create(:user, account: inbox.account, role: :administrator)

    expect { receive_webhook(ad_id: 'ad-1') }.to have_enqueued_job(ActionCableBroadcastJob)
      .with([admin.pubsub_token], 'instagram_comments.updated', hash_including(inbox_id: inbox.id))

    expect(comments.sole).to have_attributes(external_id: '9_1', parent_external_id: nil, username: 'Maria Silva', text: 'Quero!',
                                             from_me: false, commented_at: Time.zone.at(time), ad_external_id: 'ad-1')
    expect(comments.sole.instagram_post).to have_attributes(external_id: 'page-1_9', caption: 'Promo', comments_count: 1)
    expect(a_request(:post, "#{api}9_1/comments")).not_to have_been_made
    expect(inbox.conversations).to be_empty
  end

  it 'has it answered only when an automation is turned on' do
    automation = create(:instagram_comment_automation, inbox: inbox, enabled_at: nil)
    expect { receive_webhook }.not_to have_enqueued_job(Instagram::CommentAutomationJob)

    automation.update!(enabled_at: 1.year.ago)
    expect { receive_webhook }.to have_enqueued_job(Instagram::CommentAutomationJob).with(comments.sole)
    expect { receive_webhook(verb: 'edited', message: 'Quero 2') }.not_to have_enqueued_job(Instagram::CommentAutomationJob)
  end

  it 'takes what the page said as the answer, also below a reply' do
    receive_webhook
    receive_webhook(comment_id: '9_2', parent_id: '9_1', message: 'Tem azul?')
    receive_webhook(comment_id: '9_3', parent_id: '9_2', message: 'Tem!', from: { id: 'page-1', name: 'Minha Loja' }, created_time: time + 60)

    expect(comments.find_by(external_id: '9_3')).to have_attributes(from_me: true, parent_external_id: '9_1')
    expect(comments.awaiting_reply).to be_empty
  end

  it 'brings the whole thread of a reply when it is not here yet' do
    second = { id: '9_2', message: 'Oi', created_time: '2026-12-01T11:00:00+0000', parent: { id: '9_1' } }
    first = { id: '9_1', message: 'Primeiro', created_time: '2026-12-01T10:00:00+0000' }
    [first, second].each { |body| stub_request(:get, "#{api}#{body[:id]}").with(query: hash_including({})).to_return_json(body: body) }

    receive_webhook(comment_id: '9_3', parent_id: '9_2')

    expect(comments.top_level.sole.external_id).to eq('9_1')
    expect(comments.in_thread('9_1').pluck(:external_id)).to contain_exactly('9_1', '9_2', '9_3')
  end

  it 'follows what is changed, hidden and deleted on Facebook', :aggregate_failures do
    receive_webhook
    receive_webhook(verb: 'edited', message: 'Quero dois!')
    expect(comments.sole.text).to eq('Quero dois!')

    receive_webhook(verb: 'hide')
    expect(comments.sole.hidden).to be(true)
    receive_webhook(verb: 'unhide')
    expect(comments.sole.hidden).to be(false)

    receive_webhook(verb: 'remove')
    expect(comments.sole).to have_attributes(text: nil, deleted_at: be_present)
    receive_webhook(verb: 'edited', message: 'Voltei')
    receive_webhook
    expect(comments.sole.text).to be_nil
  end

  it 'does not bring back the words of who was anonymized' do
    receive_webhook
    comments.sole.update!(from_external_id: "#{InstagramComment::ANONYMIZED_PREFIX}1", username: nil, text: '[removido]')
    receive_webhook(verb: 'edited', message: 'Sou a Maria')

    expect(comments.sole.text).to eq('[removido]')
  end

  it 'ignores reactions, posts, pages that are not here and accounts with the module off' do
    receive_webhook(item: 'reaction')
    receive_webhook(verb: 'like')
    described_class.perform_now({ id: 'page-2', time: time, changes: [{ field: 'feed', value: value }] })
    allow(AccountModules).to receive(:enabled?).with(inbox.account, 'channel_facebook').and_return(false)
    receive_webhook

    expect(InstagramComment.count).to eq(0)
  end
end
