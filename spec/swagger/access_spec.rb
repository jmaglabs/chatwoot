require 'rails_helper'

# Calls every route of the API reference with each kind of token and compares the answer with what the page says.
# A new route with an id in its address needs a record in `records`: without it, the answer is 404 and says nothing.
RSpec.describe 'API reference access', type: :request do
  include_context 'with the records of the API reference'

  let(:operations) do
    paths = ApiReference::Document.new(brand: 'Exemplo', base_url: 'https://exemplo.com.br').as_json['paths']
    paths.flat_map { |path, item| item.slice(*ApiReference::Document::METHODS).map { |verb, operation| [verb, path, operation] } }
  end

  # Enough for the routes that look for a record of the body before they answer.
  let(:body) do
    { inbox_id: inbox.id, user_ids: [agent.id], contact_id: conversation.contact_id, base_contact_id: conversation.contact_id,
      mergee_contact_id: create(:contact, account: account).id, template_id: 'quiet_customer' }
  end

  # An installation with every system: the short links need an address of their own (ShortLinks).
  around { |example| with_modified_env(SHORT_LINKS_DOMAIN: 'links.exemplo.com.br', &example) }

  before do
    stub_request(:any, /.*/).to_return(status: 503) # nothing here talks to another service
    records
    body
  end

  def public_operations
    operations.select { |_, _, operation| operation['security'].blank? }
  end

  def platform_operations
    operations.select { |_, _, operation| accepts?(operation, 'platformApp') }
  end

  def user_operations
    operations - public_operations - platform_operations
  end

  def accepts?(operation, kind)
    Array(operation['security']).any? { |option| option.keys.first.start_with?(kind) }
  end

  def admin_only?(operation)
    operation['x-permission'] == 'administrator'
  end

  def address(path, user)
    parts = path.split('/')
    parts.each_with_index.map do |part, index|
      next part unless part.start_with?('{')
      next inbox_for(path).id if part == '{inbox_id}'

      keys = [parts[(index - 2)..(index - 1)].join('/'), part, parts[index - 1]]
      keys.filter_map { |key| records[key] || personal_records[user][key] }.first || 0
    end.join('/')
  end

  # Each channel has its own routes: they need an inbox of that channel.
  def inbox_for(path)
    channel_inboxes.find { |part, _| path.include?(part) }&.last || inbox
  end

  # One line per route with an answer that the block refuses. Nothing a call writes reaches the next one.
  def wrong_answers(list, token)
    user = AccessToken.find_by(token: token)&.owner
    list.filter_map do |verb, path, operation|
      url = address(path, user)
      ActiveRecord::Base.transaction(requires_new: true) do
        process(verb, url, params: body.merge(inbox_id: inbox_for(path).id), headers: { 'api_access_token' => token }.compact,
                           as: (:json unless verb == 'get'))
        raise ActiveRecord::Rollback
      end
      "#{verb.upcase} #{path}: #{response.status}" unless yield(response.status, operation)
    end
  end

  it 'refuses a call without a token in every route that is not public' do
    expect(wrong_answers(operations - public_operations, nil) { |status| status == 401 }).to eq([])
  end

  it 'lets an administrator use every route of an account' do
    own_filters = user_operations.select { |_, path, _| path.include?('{custom_filter_id}') }

    expect(wrong_answers(user_operations - own_filters, admin.access_token.token) { |status| [401, 403, 404].exclude?(status) }).to eq([])
  end

  it 'lets an agent use only the routes that do not say "administrator"' do
    wrong = wrong_answers(user_operations, agent.access_token.token) do |status, operation|
      admin_only?(operation) ? [401, 403].include?(status) : [401, 403, 404].exclude?(status)
    end

    expect(wrong).to eq([])
  end

  it 'refuses the routes of a module that is off in the account' do
    with_module = user_operations.select { |_, _, operation| operation['x-module'] }
    account.disable_features!(*with_module.map { |_, _, operation| operation['x-module'] }.uniq)

    expect(wrong_answers(with_module, admin.access_token.token) { |status| status == 403 }).to eq([])
  end

  it 'lets a robot use only the routes that say so' do
    create(:agent_bot_inbox, inbox: inbox, agent_bot: agent_bot)
    wrong = wrong_answers(user_operations, agent_bot.access_token.token) do |status, operation|
      accepts?(operation, 'agentBot') ? [401, 403].exclude?(status) : status == 401
    end

    expect(wrong).to eq([])
  end

  it 'lets only the token of a platform app use the routes of the installation' do
    expect(wrong_answers(platform_operations, admin.access_token.token) { |status| status == 401 }).to eq([])

    get '/platform/api/v1/agent_bots', headers: { 'api_access_token' => create(:platform_app).access_token.token }
    expect(response).to have_http_status(:ok)
  end
end
