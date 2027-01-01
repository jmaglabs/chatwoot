require 'rails_helper'

RSpec.describe 'Instagram comments API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:channel) do
    create(:channel_instagram, account: account, auth_type: 'unified_login', instagram_id: 'ig-1', provider_name: 'minhaloja', expires_at: nil)
  end
  let(:inbox) { channel.inbox }
  let(:instagram_post) { create(:instagram_post, inbox: inbox) }
  let!(:comment) { create(:instagram_comment, instagram_post: instagram_post, external_id: 'c1') }
  let(:base) { "/api/v1/accounts/#{account.id}" }

  before { create(:inbox_member, inbox: inbox, user: agent) }

  def create_page
    stub_request(:post, %r{graph.facebook.com/.*/subscribed_apps}).to_return_json(body: { success: true })
    create(:channel_facebook_page, account: account, page_id: 'page-1', inbox: create(:inbox, account: account))
  end

  def call(method, path, user: agent, **params)
    public_send(method, "#{base}/#{path}", params: params, headers: user.create_new_auth_token, as: method == :get ? nil : :json)
  end

  def body
    response.parsed_body
  end

  def stub_graph(method, path, status: 200, **answer)
    stub_request(method, "#{channel.base_uri}/#{path}").to_return_json(status: status, body: answer)
  end

  describe 'reading' do
    it 'lists the posts of the inbox with what still waits for an answer' do
      create(:instagram_comment, instagram_post: instagram_post, answered_at: Time.current)

      call(:get, 'instagram_posts')

      expect(response).to have_http_status(:ok)
      expect(body['payload'].sole).to include('id' => instagram_post.id, 'caption' => 'Post de teste', 'awaiting_count' => 1)
      expect(body['meta']).to include('inbox_id' => inbox.id, 'awaiting_count' => 1,
                                      'inboxes' => [{ 'id' => inbox.id, 'name' => inbox.name, 'username' => 'minhaloja',
                                                      'account' => '@minhaloja', 'label' => "#{inbox.name} (@minhaloja)" }])
    end

    it 'lists the threads with their replies, the last one spoken first' do
      create(:instagram_comment, instagram_post: instagram_post, parent_external_id: 'c1', text: 'Oi', from_me: true, user: agent)
      newer = create(:instagram_comment, instagram_post: instagram_post, commented_at: 1.minute.ago)

      call(:get, 'instagram_comments', inbox_id: inbox.id, post_id: instagram_post.id)

      expect(body['payload'].pluck('id')).to eq([newer.id, comment.id])
      expect(body['payload'].last['replies'].sole).to include('text' => 'Oi', 'from_me' => true, 'user_name' => agent.available_name)
      expect(body['meta']['next_page']).to be_nil
    end

    it 'filters what waits for an answer, also inside a thread, and what is hidden' do
      comment.update!(answered_at: Time.current)
      create(:instagram_comment, instagram_post: instagram_post, parent_external_id: 'c1')
      hidden = create(:instagram_comment, instagram_post: instagram_post, hidden: true)

      call(:get, 'instagram_comments', inbox_id: inbox.id, filter: 'awaiting')
      expect(body['payload'].pluck('id')).to eq([comment.id])

      call(:get, 'instagram_comments', inbox_id: inbox.id, filter: 'hidden')
      expect(body['payload'].pluck('id')).to eq([hidden.id])
    end

    it 'goes page by page' do
      stub_const('Api::V1::Accounts::InstagramCommentsController::PER_PAGE', 2)
      create_list(:instagram_comment, 2, instagram_post: instagram_post)

      call(:get, 'instagram_comments', inbox_id: inbox.id)
      expect([body['payload'].size, body['meta']['next_page']]).to eq([2, 2])

      call(:get, 'instagram_comments', inbox_id: inbox.id, page: 2)
      expect([body['payload'].size, body['meta']['next_page']]).to eq([1, nil])
    end

    it 'shows nothing of an inbox the agent is not in, nor of another account' do
      stranger = create(:user, account: account, role: :agent)
      call(:get, 'instagram_posts', user: stranger)
      expect(body).to include('payload' => [], 'meta' => include('inboxes' => []))

      call(:get, 'instagram_comments', user: stranger, inbox_id: inbox.id)
      expect(body['payload']).to eq([])

      call(:post, "instagram_comments/#{comment.id}/reply", user: stranger, text: 'Oi')
      expect(response).to have_http_status(:not_found)
    end

    it 'is closed without the module' do
      allow(AccountModules).to receive(:enabled?).and_call_original
      allow(AccountModules).to receive(:enabled?).with(account, a_string_matching(/\Achannel_(instagram|facebook)\z/)).and_return(false)

      call(:get, 'instagram_posts')

      expect(response).to have_http_status(:forbidden)
    end

    it 'shows only the inboxes of the module that is on' do
      page = create_page.inbox
      create(:inbox_member, inbox: page, user: agent)
      allow(AccountModules).to receive(:enabled?).and_call_original

      { 'channel_instagram' => page, 'channel_facebook' => inbox }.each do |off, shown|
        allow(AccountModules).to receive(:enabled?).with(account, 'channel_instagram').and_return(off != 'channel_instagram')
        allow(AccountModules).to receive(:enabled?).with(account, 'channel_facebook').and_return(off != 'channel_facebook')
        call(:get, 'instagram_posts')

        expect(response).to have_http_status(:ok)
        expect(body.dig('meta', 'inboxes').pluck('id')).to eq([shown.id])
      end
    end

    it 'reads posts and comments from Instagram' do
      stub_request(:get, "#{channel.base_uri}/ig-1/media").with(query: hash_including({})).to_return_json(body: { data: [{ id: 'm9' }] })
      stub_request(:get, "#{channel.base_uri}/#{instagram_post.external_id}/comments").with(query: hash_including({ 'after' => 'abc' }))
                                                                                      .to_return_json(body: { data: [] })

      call(:post, 'instagram_posts/sync', inbox_id: inbox.id)
      expect(body['payload'].sole['comments_count']).to eq(0)

      call(:post, "instagram_posts/#{instagram_post.id}/sync_comments", after: 'abc')
      expect(body).to eq('meta' => { 'after' => nil })
    end
  end

  describe 'public reply' do
    it 'replies on Instagram and leaves the thread answered' do
      request = stub_graph(:post, 'c1/replies', id: 'r1').with(body: { message: 'Custa R$ 10' })

      call(:post, "instagram_comments/#{comment.id}/reply", text: ' Custa R$ 10 ')

      expect(request).to have_been_requested.once
      expect(body).to include('id' => comment.id, 'awaiting_reply' => false)
      expect(body['replies'].sole).to include('text' => 'Custa R$ 10', 'from_me' => true, 'user_name' => agent.available_name)
    end

    it 'does not repeat the reply when the webhook tells of it' do
      stub_graph(:post, 'c1/replies', id: 'r1')
      call(:post, "instagram_comments/#{comment.id}/reply", text: 'Oi')

      change = { field: 'comments', value: { id: 'r1', parent_id: 'c1', text: 'Oi', from: { id: 'x', username: 'minhaloja' },
                                             media: { id: instagram_post.external_id } } }
      Webhooks::InstagramEventsJob.perform_now([{ id: 'ig-1', time: Time.current.to_i, changes: [change] }])

      expect(inbox.instagram_comments.find_by(external_id: 'r1').user).to eq(agent)
      expect(inbox.instagram_comments.count).to eq(2)
    end

    it 'refuses an empty text and a hidden comment without asking Instagram' do
      call(:post, "instagram_comments/#{comment.id}/reply", text: ' ')
      expect(body['code']).to eq('blank')

      comment.update!(hidden: true)
      call(:post, "instagram_comments/#{comment.id}/reply", text: 'Oi')
      expect(response).to have_http_status(:unprocessable_entity)
      expect(body['code']).to eq('not_repliable')
    end

    it 'says why when Instagram refuses, and keeps nothing' do
      stub_graph(:post, 'c1/replies', status: 403, error: { code: 10 })

      call(:post, "instagram_comments/#{comment.id}/reply", text: 'Oi')

      expect(response).to have_http_status(:unprocessable_entity)
      expect(body).to include('code' => 'permission', 'error' => I18n.t('instagram_comments.errors.permission'))
      expect(inbox.instagram_comments.sole).to be_awaiting_reply
    end
  end

  describe 'private reply' do
    let(:private_reply) { call(:post, "instagram_comments/#{comment.id}/private_reply", text: 'Oi, Maria!') }

    it 'sends one message and keeps it in a conversation of who sent it' do
      request = stub_graph(:post, 'ig-1/messages', recipient_id: 'person-1', message_id: 'mid-1')
                .with(body: { recipient: { comment_id: 'c1' }, message: { text: 'Oi, Maria!' } })

      private_reply

      conversation = inbox.conversations.sole
      expect(request).to have_been_requested.once
      expect(conversation).to have_attributes(assignee: agent, contact: have_attributes(name: 'maria'))
      expect(conversation.messages.outgoing.sole).to have_attributes(content: 'Oi, Maria!', source_id: 'mid-1', sender: agent)
      expect(body).to include('conversation_id' => conversation.display_id, 'awaiting_reply' => false,
                              'can' => include('private_reply' => false, 'reply' => true))
    end

    it 'is not sent again by the message it creates' do
      stub_graph(:post, 'ig-1/messages', recipient_id: 'person-1', message_id: 'mid-1')
      perform_enqueued_jobs(only: SendReplyJob) { private_reply }

      expect(a_request(:post, "#{channel.base_uri}/ig-1/messages")).to have_been_made.once
    end

    it 'goes once per comment and up to 7 days after it' do
      comment.update!(private_replied_at: Time.current)
      private_reply
      expect(body['code']).to eq('not_private_repliable')

      comment.update!(private_replied_at: nil, commented_at: 8.days.ago)
      call(:post, "instagram_comments/#{comment.id}/private_reply", text: 'Oi')
      expect(body['code']).to eq('not_private_repliable')
    end

    it 'can be tried again when Instagram refuses' do
      stub_graph(:post, 'ig-1/messages', status: 400, error: { code: 100 })

      private_reply

      expect(response).to have_http_status(:unprocessable_entity)
      expect(comment.reload).to be_private_repliable
      expect(inbox.conversations).to be_empty
    end

    it 'does not go over the conversation of someone else' do
      contact_inbox = create(:contact_inbox, inbox: inbox, source_id: 'person-1')
      conversation = create(:conversation, account: account, inbox: inbox, contact: contact_inbox.contact, contact_inbox: contact_inbox,
                                           assignee: admin)

      private_reply

      expect(body).to include('code' => 'conversation_of_other', 'conversation_id' => conversation.display_id)
    end

    it 'does not go to a person in the blacklist' do
      contact_inbox = create(:contact_inbox, inbox: inbox, source_id: 'person-1')
      ContactBlacklist.add!(contact_inbox.contact)

      private_reply

      expect(body['code']).to eq('blacklisted')
    end
  end

  describe 'reply suggested by the AI' do
    let(:automation) { create(:instagram_comment_automation, inbox: inbox, ai_mode: 'suggest') }
    let!(:run) do
      automation.runs.create!(account: account, instagram_comment: comment, person_external_id: 'person-1',
                              ai_reply: 'Temos sim!', needs_approval: true)
    end
    let(:path) { "instagram_comments/#{comment.id}" }

    it 'goes with its comment, in a filter of its own' do
      create(:instagram_comment, instagram_post: instagram_post)

      call(:get, 'instagram_comments', inbox_id: inbox.id, filter: 'suggested')

      expect(body['payload'].sole).to include('id' => comment.id, 'ai' => { 'suggestion' => 'Temos sim!', 'sending' => false,
                                                                            'direct' => 'Oi, maria! Aqui está.' })
    end

    it 'publishes the text as the person left it, with the direct, only once' do
      direct = stub_graph(:post, 'ig-1/messages', recipient_id: 'person-1', message_id: 'mid-1')
      reply = stub_graph(:post, 'c1/replies', id: 'r1')

      call(:post, "#{path}/approve_suggestion", text: 'Temos sim, maria!')
      expect(response).to have_http_status(:ok)
      expect(body).to include('awaiting_reply' => false, 'ai' => nil)
      expect(body['replies'].sole).to include('text' => 'Temos sim, maria!', 'user_name' => agent.available_name)

      call(:post, "#{path}/approve_suggestion", text: 'De novo')
      expect(body['code']).to eq('not_pending')
      expect(direct).to have_been_made.once
      expect(reply).to have_been_made.once
    end

    it 'comes back when Instagram refuses, with the reason' do
      stub_graph(:post, 'ig-1/messages', status: 400, error: { code: 100 })

      call(:post, "#{path}/approve_suggestion", text: 'Temos sim, maria!')

      expect(response).to have_http_status(:unprocessable_entity)
      expect(body['error']).to eq(I18n.t('instagram_comments.automations.failures.refused'))
      expect(run.reload).to have_attributes(status: 'to_approve', ai_reply: 'Temos sim, maria!', approved_by: nil)
    end

    it 'is discarded without sending anything, and the comment keeps waiting' do
      call(:post, "#{path}/discard_suggestion")

      expect(body).to include('awaiting_reply' => true, 'ai' => { 'note' => I18n.t('instagram_comments.automations.failures.ai_discarded') })
      expect(run.reload.status).to eq('for_team')
    end

    it 'is not decided with an empty text nor by who is not in the inbox' do
      call(:post, "#{path}/approve_suggestion", text: ' ')
      expect(body['code']).to eq('blank')

      call(:post, "#{path}/discard_suggestion", user: create(:user, account: account, role: :agent))
      expect(response).to have_http_status(:not_found)
      expect(run.reload.status).to eq('to_approve')
    end
  end

  describe 'hiding and deleting' do
    def told
      Audited::Audit.where(auditable_type: 'InstagramComment').reorder(:id).map { |audit| [audit.action, audit.user, audit.audited_changes] }
    end

    it 'hides and shows a comment' do
      stub_graph(:post, 'c1', success: true)

      call(:post, "instagram_comments/#{comment.id}/hide")
      expect(body).to include('hidden' => true, 'awaiting_reply' => false)

      call(:post, "instagram_comments/#{comment.id}/unhide")
      expect(body['hidden']).to be(false)
      expect(a_request(:post, "#{channel.base_uri}/c1").with(body: { hide: false })).to have_been_made.once
      expect(told).to eq([['hide', agent, { 'inbox_id' => inbox.id }], ['unhide', agent, { 'inbox_id' => inbox.id }]])
    end

    it 'does not hide a comment of the account itself' do
      comment.update!(from_me: true)
      call(:post, "instagram_comments/#{comment.id}/hide")
      expect(body['code']).to eq('not_hideable')
      expect(told).to be_empty
    end

    it 'lets only administrators delete' do
      call(:delete, "instagram_comments/#{comment.id}")
      expect(response).to have_http_status(:unauthorized)
      expect(comment.reload.deleted_at).to be_nil
    end

    it 'deletes the comment with its replies and keeps no text' do
      reply = create(:instagram_comment, instagram_post: instagram_post, parent_external_id: 'c1')
      stub_graph(:delete, 'c1', success: true)

      call(:delete, "instagram_comments/#{comment.id}", user: admin)

      expect(response).to have_http_status(:no_content)
      expect([comment, reply].map { |item| item.reload.text }).to all(be_nil)
      expect(told).to eq([['destroy', admin, { 'inbox_id' => inbox.id }]])
      call(:get, 'instagram_comments', inbox_id: inbox.id)
      expect(body['payload']).to eq([])
    end

    it 'takes out of the list a comment already deleted in the app, but not one the login cannot see' do
      gone = { code: 100, error_subcode: 33 }
      stub_graph(:delete, 'c1', status: 400, error: gone)
      post_request = stub_request(:get, "#{channel.base_uri}/#{instagram_post.external_id}").with(query: { fields: 'id' })

      post_request.to_return_json(status: 400, body: { error: gone })
      call(:delete, "instagram_comments/#{comment.id}", user: admin)
      expect(body['code']).to eq('gone')
      expect(comment.reload.deleted_at).to be_nil

      post_request.to_return_json(body: { id: instagram_post.external_id })
      call(:delete, "instagram_comments/#{comment.id}", user: admin)
      expect(response).to have_http_status(:no_content)
      expect(comment.reload.deleted_at).to be_present
    end
  end

  describe 'a Facebook page' do
    let(:channel) { create_page }

    before do
      comment.update!(username: 'Maria Silva')
      channel.update!(provider_name: 'Loja Azul')
    end

    it 'has its comments listed, without a link to who wrote them, and answered' do
      call(:get, 'instagram_posts')
      expect(body['meta']['inboxes']).to eq([{ 'id' => inbox.id, 'name' => 'Facebook', 'username' => nil,
                                               'account' => 'Loja Azul', 'label' => 'Facebook (Loja Azul)' }])

      call(:get, 'instagram_comments', inbox_id: inbox.id, post_id: instagram_post.id)
      expect(body['payload'].sole).to include('username' => 'Maria Silva', 'profile_url' => nil)

      stub_graph(:post, 'c1/comments', id: 'c2')
      call(:post, "instagram_comments/#{comment.id}/reply", text: 'Oi!')
      expect(response).to have_http_status(:ok)
      expect(comment.reload.answered_at).to be_present
    end

    it 'says the comment is on Facebook, with the link to read it there, never by the name of the inbox of the chats' do
      inbox.update!(name: 'Messenger')
      instagram_post.update!(permalink: 'https://www.facebook.com/10/posts/20')
      comment.update!(external_id: '20_30', username: nil)
      create(:instagram_comment, instagram_post: instagram_post, external_id: '20_40', parent_external_id: '20_30', username: 'Ana')

      call(:get, 'instagram_comments', inbox_id: inbox.id, post_id: instagram_post.id)

      expect(body['payload'].sole).to include('inbox_name' => 'Facebook (Loja Azul)', 'unnamed_by_facebook' => true,
                                              'url' => 'https://www.facebook.com/10/posts/20?comment_id=30')
      expect(body['payload'].sole['replies'].sole).to include(
        'unnamed_by_facebook' => false, 'url' => 'https://www.facebook.com/10/posts/20?comment_id=30&reply_comment_id=40'
      )
    end

    it 'prefers the link that Facebook gave, and has none for who was anonymized' do
      instagram_post.update!(permalink: 'https://www.facebook.com/reel/1/')
      comment.update!(permalink: 'https://www.facebook.com/reel/2/?comment_id=3')

      call(:get, 'instagram_comments', inbox_id: inbox.id)
      expect(body['payload'].sole['url']).to eq('https://www.facebook.com/reel/2/?comment_id=3')

      comment.update!(username: nil, from_external_id: "#{InstagramComment::ANONYMIZED_PREFIX}1")
      call(:get, 'instagram_comments', inbox_id: inbox.id)
      expect(body['payload'].sole).to include('url' => nil, 'unnamed_by_facebook' => false)
    end

    it 'names the page in what was hidden there, also in the audit log' do
      inbox.update!(name: 'Messenger')
      audit = AuditLogs::Recorder.comment_moderated(comment, admin, '127.0.0.1', action: 'hide')

      expect(AuditLogs::Names.new(account.id).of(audit)).to include(inbox_id: 'Facebook (Loja Azul)')
    end

    it 'is still called Facebook when the name of the page was not saved' do
      channel.update!(provider_name: nil)
      inbox.update!(name: 'Messenger')
      create(:channel_facebook_page, account: account, page_id: 'page-2', inbox: create(:inbox, account: account))

      call(:get, 'instagram_comments', inbox_id: inbox.id, post_id: instagram_post.id)

      expect(body['payload'].sole['inbox_name']).to eq('Facebook')
    end

    it 'goes with the name of its inbox when the account has more pages' do
      inbox.update!(name: 'Loja Centro')
      create(:channel_facebook_page, account: account, page_id: 'page-2', inbox: create(:inbox, account: account))

      call(:get, 'instagram_posts')

      expect(body['meta']['inboxes'].pluck('name')).to eq(['Facebook (Loja Centro)'])
    end

    it 'has its automations listed as Facebook too' do
      create(:instagram_comment_automation, inbox: inbox)

      call(:get, 'instagram_comment_automations', user: admin)

      expect(body['payload'].sole['inbox_name']).to eq('Facebook (Loja Azul)')
    end

    it 'tells when the permission is missing, for the page to offer to connect again' do
      stub_request(:get, "#{channel.base_uri}/page-1/posts").with(query: hash_including({}))
                                                            .to_return_json(status: 400, body: { error: { code: 10 } })

      call(:post, 'instagram_posts/sync', inbox_id: inbox.id)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(body).to eq('error' => I18n.t('instagram_comments.errors.permission'), 'code' => 'permission')
      expect(channel.reload).not_to be_reauthorization_required
    end
  end
end
