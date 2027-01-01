require 'rails_helper'

# The comments of a Facebook page go through the same services as the ones of Instagram.
RSpec.describe Instagram::Comments::FacebookApi do
  let(:account) { create(:account) }
  let(:channel) do
    stub_request(:post, %r{graph.facebook.com/.*/subscribed_apps}).to_return_json(body: { success: true })
    create(:channel_facebook_page, page_id: 'page-1', account: account, inbox: create(:inbox, account: account))
  end
  let(:inbox) { channel.inbox }
  let(:api) { "#{channel.base_uri}/" }
  let(:post) { create(:instagram_post, inbox: inbox, external_id: 'page-1_9') }
  let(:question) { create(:instagram_comment, instagram_post: post, external_id: '9_1', username: 'Maria Silva') }

  def stub_graph(method, path, status: 200, **body)
    stub_request(method, "#{api}#{path}").with(query: hash_including({})).to_return_json(status: status, body: body)
  end

  describe 'reading' do
    let(:reader) { Instagram::Comments::Reader.new(inbox: inbox) }

    it 'reads the posts of the page' do
      stub_graph(:get, 'page-1/posts', paging: { next: 'url', cursors: { after: 'abc' } }, data: [
                   { id: 'page-1_9', message: 'Promo', created_time: '2026-12-20T10:00:00+0000', full_picture: 'https://cdn.test/1.jpg',
                     permalink_url: 'https://facebook.com/9', attachments: { data: [{ media_type: 'album' }] },
                     comments: { data: [], summary: { total_count: 3 } } },
                   { id: 'page-1_8', story: 'A página mudou a capa.' }
                 ])

      posts, after = reader.posts

      expect(after).to eq('abc')
      expect(posts.first).to have_attributes(external_id: 'page-1_9', caption: 'Promo', media_type: 'CAROUSEL_ALBUM', comments_count: 3,
                                             like_count: nil, thumbnail_url: 'https://cdn.test/1.jpg', permalink: 'https://facebook.com/9')
      expect(posts.last).to have_attributes(caption: 'A página mudou a capa.', comments_count: 0)
      expect(Instagram::ReadCommentsJob).to have_been_enqueued.once.with(posts.first)
    end

    it 'puts a reply to a reply in the same thread and knows what the page said' do
      nested = { id: '9_3', message: 'E verde?', from: { id: 'person-1', name: 'Maria Silva' }, created_time: '2026-12-20T12:00:00+0000',
                 parent: { id: '9_2' } }
      reply = { id: '9_2', message: 'Tem!', from: { id: 'page-1', name: 'Minha Loja' }, created_time: '2026-12-20T11:00:00+0000',
                parent: { id: '9_1' }, comments: { data: [nested] } }
      stub_graph(:get, 'page-1_9/comments', data: [
                   { id: '9_1', message: 'Tem azul?', from: { id: 'person-1', name: 'Maria Silva' }, created_time: '2026-12-20T10:00:00+0000',
                     is_hidden: false, like_count: 2, comments: { data: [reply] }, permalink_url: 'https://www.facebook.com/10/posts/9?comment_id=1' }
                 ])

      expect(reader.comments(post)).to be_nil

      expect(post.comments.top_level.sole).to have_attributes(external_id: '9_1', username: 'Maria Silva', like_count: 2)
      expect(post.comments.top_level.sole.facebook_url).to eq('https://www.facebook.com/10/posts/9?comment_id=1')
      expect(post.comments.where(parent_external_id: '9_1').order(:external_id).pluck(:external_id, :from_me)).to eq([['9_2', true], ['9_3', false]])
      expect(post.comments.awaiting_reply.pluck(:external_id)).to eq(['9_3'])
    end

    it 'says that the permission is missing without disconnecting the inbox' do
      [10, 200, 283].each do |code|
        stub_graph(:get, 'page-1/posts', status: 400, error: { code: code })
        expect { reader.posts }.to raise_error(Instagram::GraphClient::Error) { |error| expect(error.kind).to eq(:permission) }
      end
      expect(channel.reload).not_to be_reauthorization_required
    end
  end

  describe 'answering' do
    it 'replies in public, also below a reply that Facebook takes no answer to' do
      reply = create(:instagram_comment, instagram_post: post, external_id: '9_2', parent_external_id: question.external_id)
      stub_graph(:post, '9_2/comments', status: 400, error: { code: 100 })
      in_thread = stub_graph(:post, '9_1/comments', id: '9_5')

      answer = Instagram::Comments::ReplyService.new(comment: reply).perform('Oi!')

      expect(in_thread).to have_been_requested.once
      expect(answer).to have_attributes(external_id: '9_5', parent_external_id: '9_1', from_me: true, username: nil)
      expect(inbox.instagram_comments.awaiting_reply).to be_empty
    end

    it 'does not try again an answer that may have gone out' do
      reply = create(:instagram_comment, instagram_post: post, external_id: '9_2', parent_external_id: question.external_id)
      stub_request(:post, "#{api}9_2/comments").to_timeout

      expect { Instagram::Comments::ReplyService.new(comment: reply).perform('Oi!') }.to raise_error(Instagram::GraphClient::Error)
      expect(a_request(:post, "#{api}9_1/comments")).not_to have_been_made
    end

    it 'hides the comment' do
      hiding = stub_request(:post, "#{api}9_1").with(body: { is_hidden: true }).to_return_json(body: { success: true })

      Instagram::Comments::ModerationService.new(comment: question).hide(true)

      expect(hiding).to have_been_requested
      expect(question.reload.hidden).to be(true)
    end

    it 'sends the private message to who commented, who keeps the name of Facebook' do
      sending = stub_request(:post, "#{api}page-1/messages").with(body: { recipient: { comment_id: '9_1' }, message: { text: 'Oi!' } })
                                                            .to_return_json(body: { recipient_id: 'person-1', message_id: 'mid-1' })

      message = Instagram::Comments::PrivateReplyService.new(comment: question).perform('Oi!')

      expect(sending).to have_been_requested
      expect(message).to have_attributes(source_id: 'mid-1', message_type: 'outgoing')
      expect(message.conversation.contact).to have_attributes(name: 'Maria Silva')
      expect(message.conversation.contact.additional_attributes).not_to include('social_instagram_user_name')
    end

    it 'calls the person by the first name in the automations' do
      automation = build(:instagram_comment_automation, inbox: inbox)

      expect(automation.fill('Oi, {usuario}!', 'Maria Silva')).to eq('Oi, Maria!')
      expect(automation.fill('Oi, {usuario}!', '')).to eq('Oi, !')
    end
  end

  it 'anonymizes only what the person wrote, not who has the same name' do
    question.update!(username: 'maria')
    other = create(:instagram_comment, instagram_post: post, external_id: '9_7', from_external_id: 'person-2', username: 'maria')
    contact = create(:contact, account: inbox.account, additional_attributes: { 'social_instagram_user_name' => 'maria' })
    create(:contact_inbox, contact: contact, inbox: inbox, source_id: 'person-1')

    expect(InstagramComment.of_contact(contact)).to eq([question])
    expect(other.reload.username).to eq('maria')
  end
end
