require 'rails_helper'

# Each role is refused by the server, whatever the screen shows: conversations, contacts, companies,
# lists, search, counts, exports, calls, live events and notifications.
RSpec.describe 'Access of a custom role', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:colleague) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:permissions) { ['conversation_participating_manage'] }
  let(:custom_role) { create(:custom_role, account: account, permissions: permissions) }
  let(:account_user) { agent.account_users.find_by(account: account) }

  let!(:mine) { conversation_of(agent) }
  let!(:unassigned) { conversation_of(nil) }
  let!(:of_colleague) { conversation_of(colleague) }

  before { account_user.update!(custom_role: custom_role) }

  def conversation_of(assignee)
    [agent, colleague].each { |user| InboxMember.find_or_create_by!(inbox: inbox, user: user) }
    create(:conversation, account: account, inbox: inbox, assignee: assignee, contact: create(:contact, account: account, name: 'Ana Souza'))
  end

  def api(verb, path, user: agent, **params)
    public_send(verb, "/api/v1/accounts/#{account.id}/#{path}", params: params, headers: user.create_new_auth_token,
                                                                as: verb == :get ? nil : :json)
    response
  end

  def listed_ids
    api(:get, 'conversations', assignee_type: 'all', status: 'all')
    response.parsed_body['data']['payload'].pluck('id')
  end

  describe 'conversations: only their own' do
    it 'lists, counts, filters and finds only the ones of the person' do
      expect(listed_ids).to eq([mine.display_id])
      expect(response.parsed_body['data']['meta']).to include('all_count' => 1, 'unassigned_count' => 0)

      filter = { attribute_key: 'status', filter_operator: 'equal_to', values: ['all'], query_operator: nil }
      api(:post, 'conversations/filter', payload: [filter])
      expect(response.parsed_body['payload'].pluck('id')).to eq([mine.display_id])

      api(:get, 'search/conversations', q: 'Ana')
      expect(response.parsed_body['payload']['conversations'].pluck('id')).to eq([mine.display_id])
    end

    it 'does not find the messages of the others' do
      [mine, of_colleague].each { |conversation| create(:message, conversation: conversation, account: account, inbox: inbox, content: 'segredo') }

      api(:get, 'search/messages', q: 'segredo')

      expect(response.parsed_body['payload']['messages'].pluck('conversation_id')).to eq([mine.display_id])
    end

    it 'refuses to open, answer, assign or join the others' do
      [unassigned, of_colleague].each do |conversation|
        path = "conversations/#{conversation.display_id}"
        expect(api(:get, path)).to have_http_status(:unauthorized)
        expect(api(:get, "#{path}/messages")).to have_http_status(:unauthorized)
        expect(api(:post, "#{path}/messages", content: 'oi')).to have_http_status(:unauthorized)
        expect(api(:post, "#{path}/assignments", assignee_id: agent.id)).to have_http_status(:unauthorized)
        expect(api(:post, "#{path}/participants", user_ids: [agent.id])).to have_http_status(:unauthorized)
        expect(api(:get, "#{path}/exports")).to have_http_status(:unauthorized)
      end
      expect(api(:get, "conversations/#{mine.display_id}")).to have_http_status(:success)
    end

    it 'opens the ones they take part in, until they leave' do
      participant = of_colleague.conversation_participants.create!(user: agent)
      expect(api(:get, "conversations/#{of_colleague.display_id}")).to have_http_status(:success)
      expect(listed_ids).to contain_exactly(mine.display_id, of_colleague.display_id)

      expect { participant.destroy! }
        .to have_enqueued_job(ActionCableBroadcastJob)
        .with([agent.pubsub_token], 'conversation.access_revoked', { account_id: account.id, id: of_colleague.display_id })
      expect(api(:get, "conversations/#{of_colleague.display_id}")).to have_http_status(:unauthorized)
    end

    it 'does not hand over the old conversation of someone else, and keeps the one they start' do
      contact_inbox = of_colleague.contact_inbox
      inbox.update!(lock_to_single_conversation: true)
      custom_role.update!(permissions: permissions + ['contact_view'])

      expect(api(:post, 'conversations', source_id: contact_inbox.source_id, inbox_id: inbox.id, message: { content: 'oi' }))
        .to have_http_status(:unauthorized)
      expect(of_colleague.messages.where(content: 'oi')).to be_empty

      inbox.update!(lock_to_single_conversation: false)
      expect(api(:post, 'conversations', source_id: contact_inbox.source_id, inbox_id: inbox.id)).to have_http_status(:success)
      expect(account.conversations.last.assignee).to eq(agent)
    end

    it 'hides what a notification of the others says' do
      [mine, of_colleague].each do |conversation|
        create(:notification, account: account, user: agent, primary_actor: conversation, notification_type: 'conversation_creation')
      end

      api(:get, 'notifications')

      rows = response.parsed_body['data']['payload'].index_by { |row| row['primary_actor_id'] }
      expect(rows[mine.id]).to include('available' => true)
      expect(rows[of_colleague.id]).to include('available' => false)
      expect(rows[of_colleague.id]).not_to have_key('primary_actor')
    end

    it 'leaves the others out of the live events and of the calls' do
      expect(Conversations::Audience.tokens(of_colleague)).to include(colleague.pubsub_token)
      expect(Conversations::Audience.tokens(of_colleague)).not_to include(agent.pubsub_token)
      expect(Conversations::Audience.tokens(unassigned)).not_to include(agent.pubsub_token)
      expect(Conversations::Audience.tokens(mine)).to include(agent.pubsub_token)

      calls = [mine, of_colleague].map do |conversation|
        create(:twilio_voice_call, account: account, inbox: inbox, conversation: conversation,
                                   contact: conversation.contact, to_number: '+551130001234')
      end
      visible = Conversations::RoleScope.new(account_user.reload).apply_to_calls(TwilioVoiceCall.where(account: account))
      expect(visible).to eq([calls.first])
      calls.last.update!(agent: agent)
      expect(visible.reload).to match_array(calls)
    end
  end

  describe 'conversations: without a person and their own' do
    let(:permissions) { ['conversation_unassigned_manage'] }

    it 'opens those and refuses the ones of colleagues' do
      expect(listed_ids).to contain_exactly(mine.display_id, unassigned.display_id)
      expect(api(:get, "conversations/#{unassigned.display_id}")).to have_http_status(:success)
      expect(api(:get, "conversations/#{of_colleague.display_id}")).to have_http_status(:unauthorized)
    end

    it 'takes the conversation off the screen when a colleague gets it' do
      expect { unassigned.update!(assignee: colleague) }
        .to have_enqueued_job(EventDispatcherJob).at_least(:once)

      event = Events::Base.new('assignee.changed', Time.zone.now, conversation: unassigned.reload, changed_attributes: {})
      expect { ActionCableListener.instance.assignee_changed(event) }
        .to have_enqueued_job(ActionCableBroadcastJob).with([agent.pubsub_token], 'conversation.access_revoked', anything)
    end
  end

  describe 'deleting and exporting a conversation' do
    let(:permissions) { ['conversation_manage'] }

    it 'needs its own permission' do
      path = "conversations/#{unassigned.display_id}"
      expect(api(:delete, path)).to have_http_status(:unauthorized)
      expect(api(:get, "#{path}/exports")).to have_http_status(:unauthorized)

      custom_role.update!(permissions: permissions + %w[conversation_delete conversation_export])
      expect(ConversationPolicy.new({ user: agent, account: account, account_user: account_user.reload }, unassigned)).to be_export
      expect(api(:delete, path)).to have_http_status(:success)
    end
  end

  describe 'contacts: without the list' do
    let(:hidden) { of_colleague.contact }

    it 'refuses the list, the search and the filter' do
      expect(api(:get, 'contacts')).to have_http_status(:unauthorized)
      expect(api(:get, 'contacts/search', q: 'Ana')).to have_http_status(:unauthorized)
      expect(api(:post, 'contacts/filter', payload: [])).to have_http_status(:unauthorized)
      expect(api(:get, 'companies')).to have_http_status(:unauthorized)

      api(:get, 'search/contacts', q: 'Ana')
      expect(response.parsed_body['payload']['contacts']).to be_empty
    end

    it 'refuses who they do not talk to' do
      expect(api(:get, "contacts/#{hidden.id}")).to have_http_status(:unauthorized)
      expect(api(:get, "contacts/#{hidden.id}/conversations")).to have_http_status(:unauthorized)
      expect(api(:get, "contacts/#{hidden.id}/notes")).to have_http_status(:unauthorized)
      expect(api(:post, 'conversations', contact_id: hidden.id, inbox_id: inbox.id)).to have_http_status(:unauthorized)
    end

    it 'shows the contact of their conversation without letting them change it' do
      path = "contacts/#{mine.contact_id}"
      expect(api(:get, path)).to have_http_status(:success)
      expect(api(:patch, path, name: 'Outro')).to have_http_status(:unauthorized)
      expect(api(:post, "#{path}/notes", content: 'nota')).to have_http_status(:unauthorized)
      expect(api(:post, "#{path}/labels", labels: ['vip'])).to have_http_status(:unauthorized)

      custom_role.update!(permissions: permissions + ['contact_edit'])
      expect(api(:patch, path, name: 'Outro')).to have_http_status(:success)
      expect(api(:patch, "contacts/#{hidden.id}", name: 'Outro')).to have_http_status(:unauthorized)
      expect(api(:post, 'contacts', name: 'Novo')).to have_http_status(:unauthorized)
    end

    it 'does not send them the live changes of the contacts' do
      expect(Contacts::Audience.tokens(account)).to include(colleague.pubsub_token)
      expect(Contacts::Audience.tokens(account)).not_to include(agent.pubsub_token)

      custom_role.update!(permissions: permissions + ['contact_view'])
      expect(Contacts::Audience.tokens(account)).to eq(["account_#{account.id}"])
    end
  end

  describe 'contacts: with the list only' do
    let(:permissions) { %w[conversation_manage contact_view] }
    let(:contact) { of_colleague.contact }

    it 'reads everything and refuses to create, change or delete' do
      expect(api(:get, 'contacts')).to have_http_status(:success)
      expect(api(:get, "contacts/#{contact.id}")).to have_http_status(:success)
      expect(api(:post, 'contacts', name: 'Novo')).to have_http_status(:unauthorized)
      expect(api(:patch, "contacts/#{contact.id}", name: 'Outro')).to have_http_status(:unauthorized)
      expect(api(:delete, "contacts/#{contact.id}")).to have_http_status(:unauthorized)
    end

    it 'refuses to import, export, merge, change many at once and create companies' do
      expect(api(:post, 'contacts/import')).to have_http_status(:unauthorized)
      expect(api(:post, 'contacts/export')).to have_http_status(:unauthorized)
      expect(api(:post, 'actions/contact_merge', base_contact_id: contact.id, mergee_contact_id: mine.contact_id)).to have_http_status(:unauthorized)
      expect(api(:post, 'bulk_actions', type: 'Contact', ids: [contact.id], labels: { add: ['vip'] })).to have_http_status(:unauthorized)
      expect(api(:post, 'companies', company: { name: 'Nova' })).to have_http_status(:unauthorized)
    end

    it 'reads the leads and refuses to change their situation or temperature' do
      mark = create(:crm_lead_mark, account: account, contact: contact)
      path = "contacts/#{contact.id}/crm_lead"
      expect(api(:get, 'contacts', leads: true)).to have_http_status(:success)
      expect(response.parsed_body.dig('meta', 'lead_counts')).to include('open' => 1)
      expect(api(:get, path)).to have_http_status(:success)
      expect(api(:patch, path, status: 'contacted')).to have_http_status(:unauthorized)

      api(:post, 'bulk_operations/selection', type: 'Contact', ids: [contact.id])
      expect(api(:post, 'bulk_operations', selection_id: response.parsed_body['id'], action_name: 'set_lead_temperature', value: 'hot'))
        .to have_http_status(:unauthorized)
      expect(mark.reload).to have_attributes(status: 'new', temperature: nil)

      custom_role.update!(permissions: permissions + ['contact_edit'])
      expect(api(:patch, path, status: 'contacted')).to have_http_status(:success)
    end

    it 'allows each one with its permission' do
      custom_role.update!(permissions: permissions + %w[contact_edit contact_delete contact_export])

      expect(api(:post, 'contacts', name: 'Novo')).to have_http_status(:success)
      expect(api(:post, 'contacts/export')).to have_http_status(:success)
      expect(api(:delete, "contacts/#{contact.id}")).to have_http_status(:success)
    end
  end

  it 'keeps the access of who has no custom role' do
    account_user.update!(custom_role: nil)

    expect(listed_ids).to contain_exactly(mine.display_id, unassigned.display_id, of_colleague.display_id)
    expect(api(:get, "conversations/#{of_colleague.display_id}")).to have_http_status(:success)
    expect(api(:get, 'contacts')).to have_http_status(:success)
    expect(api(:patch, "contacts/#{of_colleague.contact_id}", name: 'Outro')).to have_http_status(:success)
    expect(api(:delete, "conversations/#{mine.display_id}")).to have_http_status(:unauthorized)
    expect(api(:delete, "contacts/#{mine.contact_id}")).to have_http_status(:unauthorized)
    expect(api(:post, 'contacts/export')).to have_http_status(:unauthorized)
  end
end
