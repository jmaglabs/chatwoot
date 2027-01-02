require 'rails_helper'

# The systems of a person are refused by the server, whatever the menu shows: every endpoint of an
# account belongs to a system (AccountSystemGuard) and whoever does not have it gets a 403.
RSpec.describe 'Systems of the account', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:both) { create(:user, account: account, role: :agent) }
  let(:chat_only) { person_with('chat') }
  let(:social_only) { person_with('social') }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }

  def person_with(*systems)
    create(:user, account: account, role: :agent).tap do |user|
      user.account_users.find_by(account: account).update!(systems: systems)
    end
  end

  def api(verb, path, user:, headers: user.create_new_auth_token, **params)
    public_send(verb, "/api/v1/accounts/#{account.id}/#{path}", params: params, headers: headers, as: verb == :get ? nil : :json)
    response
  end

  def refusal_of(system)
    { 'error' => "You do not have access to the #{system} system in this account.", 'code' => 'system_not_allowed' }
  end

  chat_requests = [
    [:get, 'conversations'], [:get, 'conversations/meta'], [:get, 'contacts'], [:get, 'labels'], [:get, 'macros'],
    [:get, 'canned_responses'], [:get, 'notifications'], [:get, 'custom_filters'], [:get, 'search'], [:post, 'conversations'],
    [:post, 'contacts'], [:get, 'automation_rules'], [:get, 'audit_logs'], [:get, 'inboxes/1/assignable_agents'],
    [:post, 'inboxes/1/set_agent_bot']
  ]
  social_requests = [
    [:get, 'social/posts'], [:post, 'social/posts/sync'], [:get, 'social/collections'], [:post, 'social/collections'],
    [:get, 'social/connections'], [:get, 'social/files'], [:get, 'social/story_rules'], [:get, 'social/publications'],
    [:post, 'social/publications'], [:get, 'social/overview'], [:get, 'instagram_posts'], [:get, 'instagram_comments'],
    [:get, 'instagram_comment_automations'], [:get, 'instagram_comment_reply_all'], [:get, 'google_business_connections'],
    [:get, 'google_business_reviews'], [:get, 'google_business_reviews/summary'], [:post, 'google_business_reviews/sync'],
    [:patch, 'google_business_profiles/1']
  ]
  # What an agent opens on each side without any other permission.
  social_pages = ['instagram_comments', 'google_business_reviews', 'google_business_reviews/summary', 'social/overview']
  chat_pages = %w[conversations contacts labels agents notifications]

  describe 'a person without the Chat' do
    it 'is refused on what belongs to the Chat, reads and writes' do
      chat_requests.each do |verb, path|
        expect(api(verb, path, user: social_only)).to have_http_status(:forbidden), "#{verb} #{path}: #{response.status}"
        expect(response.parsed_body).to eq(refusal_of('Chat')), "#{verb} #{path}"
      end
    end

    it 'does not create anything' do
      expect { api(:post, 'contacts', user: social_only, name: 'Ana [TESTE]') }.not_to change(Contact, :count)
      expect { api(:post, "conversations/#{conversation.display_id}/messages", user: social_only, content: 'oi') }.not_to change(Message, :count)
      expect(response).to have_http_status(:forbidden)
    end

    it 'is refused with the token of the API of the person too' do
      api(:get, 'conversations', user: social_only, headers: { api_access_token: social_only.access_token.token })

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body['code']).to eq('system_not_allowed')
    end

    it 'does not send files to a conversation' do
      create(:inbox_member, inbox: inbox, user: social_only)
      blob = { filename: 'a.png', byte_size: '1234', checksum: 'dsjbsdhbfif3874823mnsdbf', content_type: 'image/png' }

      expect { api(:post, "conversations/#{conversation.display_id}/direct_uploads", user: social_only, blob: blob) }
        .not_to change(ActiveStorage::Blob, :count)
      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body).to eq(refusal_of('Chat'))

      expect(api(:post, "conversations/#{conversation.display_id}/direct_uploads", user: both, blob: blob)).to have_http_status(:success)
    end

    it 'opens what belongs to the social media' do
      social_pages.each do |path|
        expect(api(:get, path, user: social_only)).to have_http_status(:success), "#{path}: #{response.status} #{response.body}"
      end
    end

    it 'opens the publications when the role of the person manages the social media' do
      role = create(:custom_role, account: account, permissions: %w[conversation_participating_manage social_manage])
      social_only.account_users.find_by(account: account).update!(custom_role: role)

      ['social/posts', 'social/collections', 'social/publications'].each do |path|
        expect(api(:get, path, user: social_only)).to have_http_status(:success), "#{path}: #{response.status} #{response.body}"
      end
    end

    it 'is answered in the language of the account' do
      account.update!(locale: 'pt_BR')

      expect(api(:get, 'conversations', user: social_only).parsed_body['error']).to eq('Você não tem acesso ao sistema Chat nesta conta.')
      expect(api(:get, 'social/posts', user: chat_only).parsed_body['error']).to eq('Você não tem acesso ao sistema Redes sociais nesta conta.')
    end
  end

  describe 'a person without the social media' do
    it 'is refused on what belongs to the social media, reads and writes' do
      social_requests.each do |verb, path|
        expect(api(verb, path, user: chat_only)).to have_http_status(:forbidden), "#{verb} #{path}: #{response.status}"
        expect(response.parsed_body).to eq(refusal_of('Social media')), "#{verb} #{path}"
      end
    end

    it 'opens what belongs to the Chat' do
      chat_pages.each do |path|
        expect(api(:get, path, user: chat_only)).to have_http_status(:success), "#{path}: #{response.status} #{response.body}"
      end
    end
  end

  describe 'what every system uses' do
    it 'opens the inboxes and the notification settings to whoever has any system' do
      [chat_only, social_only].each do |user|
        create(:inbox_member, inbox: inbox, user: user)

        expect(api(:get, 'inboxes', user: user)).to have_http_status(:success)
        expect(response.parsed_body['payload'].pluck('id')).to eq([inbox.id])
        expect(api(:get, "inboxes/#{inbox.id}", user: user)).to have_http_status(:success)
        expect(api(:get, 'notification_settings', user: user)).to have_http_status(:success)
        expect(api(:patch, 'notification_settings', user: user, notification_settings: { selected_email_flags: [] }))
          .to have_http_status(:success)
      end
    end

    it 'opens the profile, with the systems of the person in each account' do
      get '/api/v1/profile', headers: social_only.create_new_auth_token

      expect(response).to have_http_status(:success)
      expect(response.parsed_body['accounts'].first['systems']).to eq(%w[social])
    end
  end

  describe 'who has everything' do
    it 'lets an administrator and a person with both systems in, on both sides' do
      [admin, both].each do |user|
        (chat_pages + social_pages + ['inboxes']).each do |path|
          expect(api(:get, path, user: user)).to have_http_status(:success), "#{user.role} #{path}: #{response.status} #{response.body}"
        end
      end
      expect(api(:get, 'social/posts', user: admin)).to have_http_status(:success)
    end

    it 'keeps an administrator in, whatever is stored for them' do
      admin.account_users.find_by(account: account).update_column(:systems, []) # rubocop:disable Rails/SkipsModelValidations

      expect(api(:get, 'conversations', user: admin)).to have_http_status(:success)
      expect(api(:get, 'social/posts', user: admin)).to have_http_status(:success)
    end
  end

  describe 'bots and integrations' do
    it 'lets the token of an agent bot through: it is not a person of the account' do
      bot = create(:agent_bot, account: account)
      create(:agent_bot_inbox, agent_bot: bot, inbox: inbox)

      api(:post, "conversations/#{conversation.display_id}/toggle_status", user: nil, headers: { api_access_token: bot.access_token.token },
                                                                           status: 'resolved')

      expect(response).to have_http_status(:success)
      expect(conversation.reload.status).to eq('resolved')
    end
  end

  describe 'the system of each endpoint' do
    let(:endpoints) do
      Rails.application.routes.routes.filter_map do |route|
        controller = route.defaults[:controller].to_s
        [controller, route.defaults[:action].to_s] if controller.start_with?('api/v1/accounts/')
      end.uniq
    end

    def controller_of(path)
      "#{path.camelize}Controller".constantize
    end

    def system_of(endpoint)
      controller_of(endpoint.first).account_system_for(endpoint.last)
    end

    it 'checks the system before every action of the account' do
      unguarded = endpoints.map(&:first).uniq.reject do |path|
        controller_of(path)._process_action_callbacks.any? { |callback| callback.kind == :before && callback.filter == :ensure_account_system! }
      end

      expect(unguarded).to eq([])
    end

    it 'gives the social media its publications, comments and Google Business, and nothing else' do
      social = endpoints.select { |endpoint| system_of(endpoint) == 'social' }.map(&:first).uniq
      named = endpoints.map(&:first).uniq.grep(%r{/(social/|google_business_|instagram_(comment|post)|crm/comment_agents)})

      expect(social).to match_array(named)
      expect(social.size).to be >= 20
    end

    # The inboxes and the notification settings of the person, and what is of the whole company: the Cérebro,
    # the AI of the account, the Equipe de IA, the people and the settings. Each one asks for its own
    # permission (spec/requests/account_common_area_spec.rb). An endpoint only becomes common by entering this list.
    it 'opens to every system only what the whole company uses' do
      common = endpoints.select { |endpoint| system_of(endpoint) == 'any' }.group_by(&:first)
                        .to_h { |path, actions| [path.delete_prefix('api/v1/accounts/'), actions.map(&:last).sort] }

      expect(common).to eq(
        'activity_log' => %w[show],
        'agents' => %w[bulk_create create destroy index update],
        'callbacks' => %w[facebook_pages reauthorize_page register_facebook_page],
        'crm/ai_budget_alerts' => %w[acknowledge index summary],
        'crm/ai_models' => %w[index],
        'crm/ai_provider_keys' => %w[create destroy test_connection update],
        'crm/ai_settings' => %w[show update use_account_ai],
        'crm/ai_team_activities' => %w[approve index reject],
        'crm/ai_team_agents' => %w[index update],
        'crm/ai_usages' => %w[index],
        'crm/ai_voice_keys' => %w[create destroy test_connection update],
        'crm/ai_web_search_keys' => %w[destroy test_connection update],
        'crm/company_memories' => %w[create destroy index update],
        'crm/knowledge_files' => %w[confirm_topics create destroy discard_topics download index show topics update],
        'crm/knowledge_items' => %w[create destroy index organize update],
        'crm/knowledge_suggestions' => %w[approve bulk_review index reject],
        'crm/needs_you' => %w[show],
        'custom_roles' => %w[create destroy index update],
        'inboxes' => %w[avatar create destroy index show update],
        'instagram/authorizations' => %w[create],
        'instagram/connections' => %w[accounts create],
        'lgpd/anonymizations' => %w[index],
        'lgpd/requests' => %w[create index update],
        'lgpd/retention' => %w[show update],
        'notification_settings' => %w[show update],
        'team_members' => %w[create destroy index update],
        'teams' => %w[create destroy edit index new show update],
        'webhooks' => %w[create destroy index update]
      )
    end

    it 'gives the short links their own endpoints, and nothing else' do
      links = endpoints.select { |endpoint| system_of(endpoint) == 'links' }

      expect(links).to match_array(%w[index show create update destroy report campaigns].map { |action| ['api/v1/accounts/short_links', action] })
    end

    it 'leaves everything else to the Chat, so a new endpoint starts closed' do
      expect(endpoints.map { |endpoint| system_of(endpoint) }.uniq).to contain_exactly('chat', 'social', 'links', 'any')
      expect(Api::V1::Accounts::BaseController.account_system_for('anything')).to eq('chat')
    end

    it 'refuses a system that does not exist' do
      expect { Class.new(Api::V1::Accounts::BaseController) { account_system :unknown } }.to raise_error(ArgumentError, /unknown/)
    end
  end
end
