require 'rails_helper'

RSpec.describe 'Automatic stories API', type: :request do
  let(:account) { create(:account, reporting_timezone: 'Brasilia') }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:inbox) do
    create(:channel_instagram, account: account, auth_type: 'unified_login', instagram_id: 'ig-1', provider_name: 'minhaloja', expires_at: nil).inbox
  end
  let(:photo) { create(:social_media_file, account: account) }
  let(:collection) { create(:social_media_collection, account: account, files: [photo]) }
  let(:base) { "/api/v1/accounts/#{account.id}/social/story_rules" }
  let(:params) { { name: 'Bom dia', weekdays: [1, 3], times: ['09:00'], inbox_ids: [inbox.id], collection_id: collection.id, mentions: ['@loja'] } }

  def call(method, url = base, user: admin, **params)
    public_send(method, url, params: params, headers: user.create_new_auth_token, as: (:json unless method == :get))
  end

  def body
    response.parsed_body
  end

  it 'keeps a rule and shows it, with its next time' do
    travel_to(Time.utc(2027, 1, 4, 11)) # a Monday, 08:00 there
    call(:post, **params)

    expect(response).to have_http_status(:created)
    call(:get)
    expect(body['payload'].sole).to include(
      'name' => 'Bom dia', 'active' => true, 'weekdays' => [1, 3], 'times' => ['09:00'], 'mentions' => ['loja'], 'image_format' => 'whole',
      'created_by' => admin.available_name, 'file' => nil, 'next_at' => Time.utc(2027, 1, 4, 12).to_i,
      'collection' => { 'id' => collection.id, 'name' => collection.name, 'files_count' => 1 }
    )
    expect(body['payload'].sole['inboxes'].sole).to include('id' => inbox.id, 'network' => 'instagram', 'username' => 'minhaloja')
  end

  it 'changes one thing at a time, and takes a file in the place of the collection' do
    call(:post, **params)
    rule = account.social_story_rules.sole

    call(:patch, "#{base}/#{rule.id}", active: false)
    expect(body['payload']).to include('active' => false, 'next_at' => nil, 'weekdays' => [1, 3])
    call(:patch, "#{base}/#{rule.id}", file_id: photo.id, active: true)
    expect(rule.reload).to have_attributes(file: photo, collection: nil, active: true, inboxes: [inbox])
    call(:delete, "#{base}/#{rule.id}")
    expect(account.social_story_rules).to be_empty
  end

  it 'says what is missing, in the language of the account, and changes nothing' do
    account.update!(locale: 'pt_BR')
    call(:post, **params, inbox_ids: [], collection_id: create(:social_media_collection).id)
    expect(response).to have_http_status(:unprocessable_entity)
    expect(body['error']).to eq(I18n.t('social.stories.errors.no_network', locale: 'pt_BR'))
    expect(SocialStoryRule.count).to eq(0)

    call(:post, **params)
    call(:patch, "#{base}/#{SocialStoryRule.sole.id}", inbox_ids: [], name: 'Outro')
    expect(response).to have_http_status(:unprocessable_entity)
    expect(SocialStoryRule.sole).to have_attributes(name: 'Bom dia', inboxes: [inbox])
  end

  it 'gives what each time gave, the newest first' do
    rule = create(:social_story_rule, account: account, file: photo, inboxes: [inbox])
    story = create(:social_publication, :story, account: account, story_rule: rule, inboxes: [inbox], media: [photo], status: 'published')
    rule.slots.create!(runs_at: 2.days.ago, publication: story)
    rule.slots.create!(runs_at: 1.day.ago, error_kind: 'late')

    call(:get, "#{base}/#{rule.id}/history")
    late, sent = body['payload']
    expect(late).to include('error' => I18n.t('social.stories.slot_errors.late'), 'publication' => nil)
    expect(sent['publication']).to include('id' => story.id, 'kind' => 'story', 'story_rule' => { 'id' => rule.id, 'name' => rule.name })
  end

  it 'does not make more queries for more rules' do
    count = lambda do
      queries = []
      ActiveSupport::Notifications.subscribed(->(*, query) { queries << query }, 'sql.active_record') { call(:get) }
      queries.count { |query| !query[:cached] }
    end
    create(:social_story_rule, account: account, file: photo, inboxes: [inbox])
    create(:social_story_rule, account: account, collection: collection, inboxes: [inbox])
    call(:get)
    before = count.call
    create_list(:social_story_rule, 2, account: account, file: create(:social_media_file, account: account), inboxes: [inbox])
    create(:social_story_rule, account: account, collection: create(:social_media_collection, account: account, files: [photo]), inboxes: [inbox])

    expect(count.call).to be <= before
  end

  it 'refuses what the page never sends, without an error of the server' do
    [{ active: nil }, { image_format: 'square' }].each do |wrong|
      call(:post, **params, **wrong)
      expect(response).to have_http_status(:unprocessable_entity)
      expect(body['error']).to eq(I18n.t('social.publications.errors.page_outdated'))
    end
    call(:post, **params, name: "Bom\u0000 dia")
    expect(body['payload']).to include('name' => 'Bom dia')
  end

  context 'when the person does not work with every network' do
    let(:other) { create(:channel_instagram, account: account, auth_type: 'unified_login', instagram_id: 'ig-2', expires_at: nil).inbox }
    let(:manager) { create(:user, account: account, role: :agent) }

    before do
      manager.account_users.sole.update!(custom_role: create(:custom_role, account: account, permissions: %w[conversation_manage social_manage]))
      create(:inbox_member, user: manager, inbox: inbox)
    end

    it 'does not leave one out in silence' do
      call(:post, user: manager, **params, inbox_ids: [inbox.id, other.id])
      expect(response).to have_http_status(:unprocessable_entity)
      expect(body['error']).to eq(I18n.t('social.publications.errors.inbox_gone'))
      expect(SocialStoryRule.count).to eq(0)
    end

    it 'does not show the story that went to another network' do
      rule = create(:social_story_rule, account: account, file: photo, inboxes: [inbox])
      [other, inbox].each_with_index do |place, index|
        story = create(:social_publication, :story, account: account, story_rule: rule, inboxes: [place], media: [photo], status: 'published')
        rule.slots.create!(runs_at: index.days.ago, publication: story)
      end

      call(:get, "#{base}/#{rule.id}/history", user: manager)
      hidden, seen = body['payload']
      expect(hidden).to include('hidden' => true, 'publication' => nil, 'error' => nil)
      expect(seen).to include('hidden' => false, 'publication' => a_hash_including('kind' => 'story'))
    end
  end

  it 'is only for who manages the networks, with the networks they work with' do
    agent = create(:user, account: account, role: :agent)
    rule = create(:social_story_rule, account: account, file: photo, inboxes: [inbox])
    call(:get, user: agent)
    expect(response).to have_http_status(:unauthorized)

    manager = create(:user, account: account, role: :agent)
    manager.account_users.sole.update!(custom_role: create(:custom_role, account: account, permissions: %w[conversation_manage social_manage]))
    call(:get, user: manager)
    expect(body['payload']).to be_empty
    call(:patch, "#{base}/#{rule.id}", user: manager, active: false)
    expect(response).to have_http_status(:not_found)
  end
end
