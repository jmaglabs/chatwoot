require 'rails_helper'

RSpec.describe 'Instagram comment automations API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:channel_instagram, account: account, auth_type: 'unified_login', expires_at: nil).inbox }
  let(:instagram_post) { create(:instagram_post, inbox: inbox) }
  let(:automation) { create(:instagram_comment_automation, inbox: inbox) }

  def call(method, path = '', user: admin, **params)
    public_send(method, "/api/v1/accounts/#{account.id}/instagram_comment_automations#{path}",
                params: params, headers: user.create_new_auth_token, as: method == :get ? nil : :json)
  end

  def payload
    response.parsed_body['payload']
  end

  it 'creates one, always turned off' do
    call(:post, inbox_id: inbox.id, name: 'Link', all_posts: false, post_ids: [instagram_post.id], match_type: 'contains', keywords: ['link'],
                public_replies: ['Oi!'], direct_text: 'Aqui', direct_buttons: [{ title: 'Ver', url: 'https://loja.test' }], enabled: true)

    expect(response).to have_http_status(:ok)
    expect(payload).to include('name' => 'Link', 'enabled' => false, 'keywords' => ['link'], 'post_ids' => [instagram_post.id],
                               'direct_buttons' => [{ 'title' => 'Ver', 'url' => 'https://loja.test' }], 'inbox_name' => inbox.name)
    expect(payload['posts'].pluck('id')).to eq([instagram_post.id])
    expect(InstagramCommentAutomation.sole.enabled_at).to be_nil
  end

  it 'says what is wrong' do
    call(:post, inbox_id: inbox.id, name: 'Link', all_posts: true, match_type: 'contains', direct_text: 'Aqui')

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['message']).to eq(I18n.t('instagram_comments.automations.invalid.keywords_blank'))
  end

  it 'takes an empty choice as not chosen' do
    call(:patch, "/#{automation.id}", once_per_post: nil)

    expect(response).to have_http_status(:ok)
    expect(automation.reload.once_per_post).to be(false)
  end

  it 'turns on, keeps since when through edits, and turns off' do
    automation.update!(enabled_at: nil)

    freeze_time do
      call(:patch, "/#{automation.id}", enabled: true)
      expect(automation.reload.enabled_at).to eq(Time.current)
    end
    since = automation.enabled_at
    call(:patch, "/#{automation.id}", name: 'Outro nome', enabled: true)
    expect(automation.reload).to have_attributes(name: 'Outro nome', enabled_at: since)

    call(:patch, "/#{automation.id}", enabled: false)
    expect(payload['enabled']).to be(false)
    expect(automation.reload.enabled_at).to be_nil
  end

  it 'lists them with how many were answered and how many failed, and the history of each' do
    done, failed = create_list(:instagram_comment, 2, instagram_post: instagram_post)
    attributes = { account: account, person_external_id: 'person-1' }
    automation.runs.create!(instagram_comment: done, finished_at: Time.current, direct_sent_at: Time.current, **attributes)
    automation.runs.create!(instagram_comment: failed, finished_at: Time.current, error_code: 'gone', **attributes)

    call(:get)
    expect(payload.sole).to include('id' => automation.id, 'enabled' => true, 'done_count' => 1, 'failed_count' => 1)
    expect(response.parsed_body['meta']).to eq('paused' => false, 'ai_ready' => false)

    call(:get, "/#{automation.id}/runs")
    expect(payload.first).to include('status' => 'failed', 'error' => I18n.t('instagram_comments.automations.failures.gone'), 'direct_sent' => false)
    expect(payload.last).to include('status' => 'done', 'error' => nil, 'direct_sent' => true, 'username' => 'maria')
    expect(payload.last['post']['id']).to eq(instagram_post.id)
  end

  it 'keeps how the AI answers, off until it is chosen, and counts the suggestions to approve' do
    comment = create(:instagram_comment, instagram_post: instagram_post)
    automation.runs.create!(account: account, instagram_comment: comment, person_external_id: 'person-1', ai_reply: 'Oi!', needs_approval: true)
    expect(automation).to have_attributes(ai_mode: 'off', ai_human_topics: %w[complaint price offense])

    call(:patch, "/#{automation.id}", ai_mode: 'suggest', ai_instructions: ' Seja breve ', ai_daily_limit: 20, ai_human_topics: %w[offense x])
    expect(payload).to include('ai_mode' => 'suggest', 'ai_instructions' => 'Seja breve', 'ai_daily_limit' => 20, 'ai_human_topics' => ['offense'])
    expect(response.parsed_body['meta']).to eq('ai_ready' => false)

    call(:patch, "/#{automation.id}", ai_daily_limit: 0)
    expect(response).to have_http_status(:unprocessable_entity)

    call(:get)
    expect(payload.sole).to include('to_approve_count' => 1, 'done_count' => 0)
  end

  it 'deletes it with its history, and keeps the comments' do
    comment = create(:instagram_comment, instagram_post: instagram_post)
    automation.runs.create!(account: account, instagram_comment: comment, person_external_id: 'person-1')

    call(:delete, "/#{automation.id}")

    expect(response).to have_http_status(:no_content)
    expect(InstagramCommentAutomationRun.count).to eq(0)
    expect(InstagramComment.sole).to eq(comment)
  end

  it 'is only for administrators, in their own account' do
    create(:inbox_member, inbox: inbox, user: agent)
    call(:get, user: agent)
    expect(response).to have_http_status(:unauthorized)
    call(:patch, "/#{automation.id}", user: agent, enabled: false)
    expect(response).to have_http_status(:unauthorized)
    expect(automation.reload.enabled_at).to be_present

    other = create(:instagram_comment_automation, inbox: create(:channel_instagram, auth_type: 'unified_login', expires_at: nil).inbox)
    call(:get, "/#{other.id}")
    expect(response).to have_http_status(:not_found)
    call(:post, inbox_id: other.inbox_id, name: 'x', all_posts: true, match_type: 'any', direct_text: 'x')
    expect(response).to have_http_status(:not_found)
  end

  it 'explains every reason a comment is not answered' do
    reasons = Instagram::GraphClient::KINDS.values + %i[gone refused no_answer blank too_long not_repliable not_private_repliable blacklisted
                                                        account_paused contact_blacklisted contact_opted_out automation_off answered_by_team
                                                        ai_unavailable ai_error] +
              InstagramCommentAutomationRun::TEAM_CODES
    %i[en pt_BR].each do |locale|
      expect(reasons).to all(satisfy { |reason| I18n.exists?("instagram_comments.automations.failures.#{reason}", locale) })
    end
  end
end
