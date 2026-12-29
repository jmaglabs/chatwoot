require 'rails_helper'

RSpec.describe 'Social publications API', type: :request do
  let(:account) { create(:account, reporting_timezone: 'Brasilia') }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:channel) do
    create(:channel_instagram, account: account, auth_type: 'unified_login', instagram_id: 'ig-1', provider_name: 'minhaloja', expires_at: nil)
  end
  let(:inbox) { channel.inbox }
  let(:photo) { create(:social_media_file, account: account) }
  let(:base) { "/api/v1/accounts/#{account.id}/social/publications" }
  let(:draft) { create(:social_publication, account: account, inboxes: [inbox], media: [photo]) }

  def call(method, url = base, user: admin, **params)
    public_send(method, url, params: params, headers: user.create_new_auth_token, as: (:json unless method == :get))
  end

  def body
    response.parsed_body
  end

  describe 'creating' do
    let(:params) { { request_id: SecureRandom.uuid, caption: 'Promo', file_ids: [photo.id], inbox_ids: [inbox.id], send: 'now' } }

    it 'sends a post once, although the page asked twice' do
      expect { 2.times { call(:post, **params) } }.to have_enqueued_job(Social::PublishTargetJob).once

      publication = account.social_publications.sole
      expect(publication).to have_attributes(status: 'publishing', created_by: admin)
      expect(body['payload']).to include('id' => publication.id, 'caption' => 'Promo', 'editable' => false, 'created_by' => admin.available_name)
      expect(body['payload']['files'].pluck('id')).to eq([photo.id])
      expect(body['payload']['targets'].sole).to include('network' => 'instagram', 'username' => 'minhaloja',
                                                         'status' => 'publishing', 'error' => nil)
    end

    # The page reads the difference from the status (sentBefore.js).
    it 'answers 201 for what it kept, and 200 with the first one when that is already going out' do
      call(:post, **params)
      expect(response).to have_http_status(:created)
      call(:post, **params, caption: 'Promo nova')
      expect(response).to have_http_status(:ok)
      expect(body['payload']).to include('caption' => 'Promo', 'editable' => false)
    end

    it 'keeps what came last of a draft whose answer was lost' do
      call(:post, **params, send: 'draft')
      call(:post, **params, send: 'draft', caption: 'Promo nova')
      expect(account.social_publications.sole).to have_attributes(status: 'draft', caption: 'Promo nova')
    end

    it 'keeps nothing of what a network would not take, and says why' do
      call(:post, **params, file_ids: [])
      expect(response).to have_http_status(:unprocessable_entity)
      expect(body['error']).to eq(I18n.t('social.publications.errors.instagram_file'))

      call(:post, **params, send: 'schedule', scheduled_at: '2020-01-01T10:00')
      expect(body['error']).to eq(I18n.t('social.publications.errors.time_past'))
      expect(SocialPublication.count).to eq(0)
    end
  end

  it 'refuses what the page never sends, in the language of the account' do
    account.update!(locale: 'pt_BR')

    [{ request_id: nil }, { request_id: SecureRandom.uuid, image_format: 'round' }].each do |params|
      call(:post, **params, send: 'draft')
      expect(response).to have_http_status(:unprocessable_entity)
      expect(body).to eq('error' => 'A página está desatualizada. Recarregue e tente de novo.')
    end
  end

  describe 'reading' do
    it 'gives each group with how many there are' do
      scheduled = create(:social_publication, account: account, status: 'scheduled', scheduled_at: 1.day.from_now, inboxes: [inbox])
      publishing = create(:social_publication, account: account, status: 'publishing', inboxes: [inbox])
      failed = create(:social_publication, account: account, status: 'failed', inboxes: [inbox])
      create(:social_publication, account: account, status: 'published', inboxes: [inbox])
      create(:social_publication)
      draft

      { 'scheduled' => [publishing, scheduled], 'draft' => [draft], 'failed' => [failed] }.each do |status, publications|
        call(:get, status: status)
        expect(body['payload'].pluck('id')).to eq(publications.map(&:id))
      end
      expect(body['meta']).to include('next_page' => nil, 'timezone' => 'America/Sao_Paulo',
                                      'counts' => { 'scheduled' => 2, 'draft' => 1, 'failed' => 1, 'published' => 1 })
      expect(body['meta']['inboxes'].sole).to include('id' => inbox.id, 'network' => 'instagram', 'username' => 'minhaloja')
    end

    it 'gives only the ones of the chosen network' do
      other = create(:channel_instagram, account: account, auth_type: 'unified_login', instagram_id: 'ig-2', expires_at: nil).inbox
      draft
      chosen = create(:social_publication, account: account, inboxes: [inbox, other])

      call(:get, status: 'draft', inbox_id: other.id)
      expect(body['payload'].pluck('id')).to eq([chosen.id])
      expect(body['meta']['counts']).to include('draft' => 1)
    end

    it 'gives what has a time in the month of the account, except what is already a post' do
      inside = create(:social_publication, account: account, status: 'scheduled', scheduled_at: Time.utc(2027, 2, 1, 2, 59), inboxes: [inbox])
      create(:social_publication, account: account, status: 'scheduled', scheduled_at: Time.utc(2027, 2, 1, 3), inboxes: [inbox])
      create(:social_publication, account: account, status: 'published', scheduled_at: Time.utc(2027, 1, 10), inboxes: [inbox])

      call(:get, month: '2027-01')
      expect(body['payload'].pluck('id')).to eq([inside.id])
    end

    it 'does not make more queries for more posts' do
      load = lambda do
        queries = []
        ActiveSupport::Notifications.subscribed(->(*, query) { queries << query }, 'sql.active_record') { call(:get, status: 'draft') }
        queries.count { |query| !query[:cached] }
      end
      draft
      load.call
      before = load.call
      create_list(:social_publication, 3, account: account, inboxes: [inbox], media: [create(:social_media_file, account: account)])
      expect(load.call).to be <= before
    end
  end

  describe 'stories' do
    let(:params) { { kind: 'story', request_id: SecureRandom.uuid, file_ids: [photo.id], inbox_ids: [inbox.id], send: 'schedule' } }

    it 'schedules a story, apart from the posts, and keeps it in the list after it goes out' do
      time = 1.day.from_now.strftime('%Y-%m-%dT%H:%M')
      call(:post, **params, scheduled_at: time, caption: 'ignored', mentions: ['@loja'])
      expect(body['payload']).to include('kind' => 'story', 'status' => 'scheduled', 'image_format' => 'whole', 'mentions' => ['loja'],
                                         'caption' => nil, 'story_rule' => nil)

      call(:get, status: 'scheduled')
      expect(body['payload']).to be_empty
      SocialPublication.sole.published!
      call(:get, kind: 'story', status: 'published')
      expect(body['payload'].size).to eq(1)
      expect(body['meta']['counts']).to include('scheduled' => 0, 'published' => 1)
    end

    it 'takes one file, of a length that fits' do
      call(:post, **params, send: 'now', file_ids: [photo.id, create(:social_media_file, account: account).id])
      expect(body['error']).to eq(I18n.t('social.stories.errors.one_file'))
      call(:post, **params, send: 'now', file_ids: [create(:social_media_file, account: account, kind: 'video', duration_ms: 61_000).id])
      expect(body['error']).to eq(I18n.t('social.stories.errors.video_length'))
      expect(SocialPublication.count).to eq(0)
    end
  end

  describe 'changing' do
    it 'edits, schedules, takes back to the drafts and deletes' do
      call(:patch, "#{base}/#{draft.id}", caption: 'Outra', file_ids: [photo.id], inbox_ids: [inbox.id], send: 'schedule',
                                          scheduled_at: 1.day.from_now.strftime('%Y-%m-%dT%H:%M'))
      expect(body['payload']).to include('caption' => 'Outra', 'status' => 'scheduled', 'editable' => true)

      call(:post, "#{base}/#{draft.id}/cancel")
      expect(body['payload']['status']).to eq('draft')
      call(:post, "#{base}/#{draft.id}/cancel")
      expect(response).to have_http_status(:unprocessable_entity)

      call(:delete, "#{base}/#{draft.id}")
      expect(response).to have_http_status(:no_content)
      expect(photo.reload).to be_present
    end

    it 'does not change or delete what is on its way' do
      call(:post, "#{base}/#{draft.id}/publish")
      expect(body['payload']['status']).to eq('publishing')

      { patch: '', delete: '', post: '/cancel' }.each do |method, path|
        call(method, "#{base}/#{draft.id}#{path}", caption: 'Outra')
        expect(response).to have_http_status(:unprocessable_entity)
        expect(body['error']).to eq(I18n.t('social.publications.errors.already_sent'))
      end
    end
  end

  describe 'after a failure' do
    let(:target) { draft.targets.sole }

    before { draft.failed! }

    it 'says why in plain words and tries again' do
      target.update!(status: 'failed', error_kind: 'daily_limit', error_detail: 'code 9')
      call(:get, "#{base}/#{draft.id}")
      texts = I18n.t('social.publications.failures.daily_limit').stringify_keys
      expect(body['payload']['targets'].sole['error']).to eq('kind' => 'daily_limit', **texts)

      expect { call(:post, "#{base}/#{draft.id}/retry") }.to have_enqueued_job(Social::PublishTargetJob).with(target)
      expect(body['payload']['status']).to eq('publishing')
    end

    it 'takes the word of the person about an uncertain one' do
      target.update!(status: 'unconfirmed', error_kind: 'unconfirmed', step_at: 1.hour.ago)
      expect { call(:post, "#{base}/#{draft.id}/retry") }.not_to have_enqueued_job(Social::PublishTargetJob)

      call(:post, "#{base}/#{draft.id}/confirm", target_id: target.id)
      expect(body['payload']).to include('status' => 'published')
      call(:post, "#{base}/#{draft.id}/confirm", target_id: target.id)
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'who may' do
    let(:agent) { create(:user, account: account, role: :agent) }

    it 'is for administrators and the roles that allow it, each in their own networks' do
      call(:get, "#{base}/#{draft.id}", user: agent)
      expect(response).to have_http_status(:unauthorized)

      agent.account_users.first.update!(custom_role: create(:custom_role, account: account, permissions: %w[conversation_manage social_manage]))
      call(:get, "#{base}/#{draft.id}", user: agent)
      expect(response).to have_http_status(:not_found)
      call(:post, user: agent, request_id: SecureRandom.uuid, file_ids: [photo.id], inbox_ids: [inbox.id], send: 'now')
      expect(body['error']).to eq(I18n.t('social.publications.errors.inbox_gone'))
      call(:post, user: agent, request_id: draft.request_id, caption: 'Outra', send: 'draft')
      expect(response).to have_http_status(:not_found)
      expect(draft.reload.caption).not_to eq('Outra')

      create(:inbox_member, inbox: inbox, user: agent)
      call(:get, "#{base}/#{draft.id}", user: agent)
      expect(response).to have_http_status(:ok)
    end

    it 'does not reach another account' do
      call(:get, "#{base}/#{create(:social_publication).id}")
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'the networks' do
    it 'says which ones let us post' do
      allow(Social::Permissions).to receive(:new).and_return(instance_double(Social::Permissions, granted?: nil))
      inbox
      call(:get, "/api/v1/accounts/#{account.id}/social/connections")
      expect(body['payload'].sole).to include('id' => inbox.id, 'network' => 'instagram', 'can_publish' => nil, 'can_comment' => nil)
      expect(body['meta']).to eq('timezone' => 'America/Sao_Paulo')

      channel.prompt_reauthorization!
      call(:get, "/api/v1/accounts/#{account.id}/social/connections")
      expect(body['payload'].sole).to include('can_publish' => false, 'can_comment' => false)
    end
  end
end
