require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::MacrosController', type: :request do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:administrator) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:agent_1) { create(:user, account: account, role: :agent) }

  before do
    create(:macro, account: account, created_by: administrator, updated_by: administrator, visibility: :global)
    create(:macro, account: account, created_by: administrator, updated_by: administrator, visibility: :global)
    create(:macro, account: account, created_by: administrator, updated_by: administrator, visibility: :personal)
    create(:macro, account: account, created_by: agent, updated_by: agent, visibility: :personal)
    create(:macro, account: account, created_by: agent, updated_by: agent, visibility: :personal)
    create(:macro, account: account, created_by: agent_1, updated_by: agent_1, visibility: :personal)
  end

  describe 'GET /api/v1/accounts/{account.id}/macros' do
    context 'when it is an authenticated administrator' do
      it 'returns all records in the account' do
        get "/api/v1/accounts/#{account.id}/macros",
            headers: administrator.create_new_auth_token

        visible_macros = account.macros.global.or(account.macros.personal.where(created_by_id: administrator.id)).order(:id)

        expect(response).to have_http_status(:success)
        body = response.parsed_body

        expect(body['payload'].length).to eq(visible_macros.count)

        expect(body['payload'].first['id']).to eq(visible_macros.first.id)
        expect(body['payload'].last['id']).to eq(visible_macros.last.id)
      end
    end

    context 'when it is an authenticated agent' do
      it 'returns all records in account and created_by the agent' do
        get "/api/v1/accounts/#{account.id}/macros",
            headers: agent.create_new_auth_token

        expect(response).to have_http_status(:success)

        body = response.parsed_body
        visible_macros = account.macros.global.or(account.macros.personal.where(created_by_id: agent.id)).order(:id)

        expect(body['payload'].length).to eq(visible_macros.count)
        expect(body['payload'].first['id']).to eq(visible_macros.first.id)
        expect(body['payload'].last['id']).to eq(visible_macros.last.id)
      end
    end

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/macros"

        expect(response).to have_http_status(:unauthorized)
      end
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/macros' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/macros"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:params) do
        {
          'name': 'Add label, send message and close the chat, remove label',
          'actions': [
            {
              'action_name': :add_label,
              'action_params': %w[support priority_customer]
            },
            {
              'action_name': :remove_assigned_agent
            },
            {
              'action_name': :remove_assigned_team
            },
            {
              'action_name': :send_message,
              'action_params': ['Welcome to the chatwoot platform.']
            },
            {
              'action_name': :resolve_conversation
            },
            {
              'action_name': :remove_label,
              'action_params': %w[support]
            }
          ],
          visibility: 'global',
          created_by_id: administrator.id
        }.with_indifferent_access
      end

      it 'creates the macro' do
        post "/api/v1/accounts/#{account.id}/macros",
             params: params,
             headers: administrator.create_new_auth_token

        expect(response).to have_http_status(:success)

        json_response = response.parsed_body

        expect(json_response['payload']['name']).to eql(params['name'])
        expect(json_response['payload']['visibility']).to eql(params['visibility'])
        expect(json_response['payload']['created_by']['id']).to eql(administrator.id)
      end

      it 'sets visibility default to personal for agent' do
        post "/api/v1/accounts/#{account.id}/macros",
             params: params,
             headers: agent.create_new_auth_token

        expect(response).to have_http_status(:success)

        json_response = response.parsed_body

        expect(json_response['payload']['name']).to eql(params['name'])
        expect(json_response['payload']['visibility']).to eql('personal')
        expect(json_response['payload']['created_by']['id']).to eql(agent.id)
      end

      it 'lets an agent create and run a personal macro that waits for silence' do
        conversation = create(:conversation, account: account)
        create(:inbox_member, user: agent, inbox: conversation.inbox)
        params[:actions] = [{ 'action_name': :wait_for_silence, 'action_params': %w[2 hours] }, { 'action_name': :resolve_conversation }]
        post "/api/v1/accounts/#{account.id}/macros", params: params, headers: agent.create_new_auth_token
        macro = account.macros.find(response.parsed_body['payload']['id'])
        expect(macro).to be_personal

        perform_enqueued_jobs(only: MacrosExecutionJob) do
          post "/api/v1/accounts/#{account.id}/macros/#{macro.id}/execute",
               params: { conversation_ids: [conversation.display_id] }, headers: agent.create_new_auth_token
        end
        expect(macro.runs.waiting.sole).to have_attributes(user: agent, conversation: conversation)
      end

      it 'Saves file in the macros actions to send an attachments' do
        blob = ActiveStorage::Blob.create_and_upload!(
          io: Rails.root.join('spec/assets/avatar.png').open,
          filename: 'avatar.png',
          content_type: 'image/png'
        )

        params[:actions] = [
          {
            'action_name': :send_message,
            'action_params': ['Welcome to the chatwoot platform.']
          },
          {
            'action_name': :send_attachment,
            'action_params': [blob.signed_id]
          }
        ]

        post "/api/v1/accounts/#{account.id}/macros",
             headers: administrator.create_new_auth_token,
             params: params

        macro = account.macros.last
        expect(macro.files.presence).to be_truthy
        expect(macro.files.count).to eq(1)
      end

      it 'returns error for invalid attachment blob_id' do
        params[:actions] = [
          {
            'action_name': :send_attachment,
            'action_params': ['invalid_blob_id']
          }
        ]

        post "/api/v1/accounts/#{account.id}/macros",
             headers: administrator.create_new_auth_token,
             params: params

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['error']).to eq(I18n.t('errors.attachments.invalid'))
      end

      it 'returns error for a blob attached in another account' do
        other_macro = create(:macro, account: create(:account))
        other_macro.files.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')

        params[:actions] = [
          {
            'action_name': :send_attachment,
            'action_params': [other_macro.files.first.blob.signed_id]
          }
        ]

        post "/api/v1/accounts/#{account.id}/macros",
             headers: administrator.create_new_auth_token,
             params: params

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['error']).to eq(I18n.t('errors.attachments.invalid'))
      end

      it 'stores the original blob_id in action_params after create' do
        blob = ActiveStorage::Blob.create_and_upload!(
          io: Rails.root.join('spec/assets/avatar.png').open,
          filename: 'avatar.png',
          content_type: 'image/png'
        )

        params[:actions] = [
          {
            'action_name': :send_attachment,
            'action_params': [blob.signed_id]
          }
        ]

        post "/api/v1/accounts/#{account.id}/macros",
             headers: administrator.create_new_auth_token,
             params: params

        macro = account.macros.last
        attachment_action = macro.actions.find { |a| a['action_name'] == 'send_attachment' }
        expect(attachment_action['action_params'].first).to be_a(Integer)
        expect(attachment_action['action_params'].first).to eq(macro.files.first.blob_id)
      end
    end
  end

  describe 'PUT /api/v1/accounts/{account.id}/macros/{macro.id}' do
    let!(:macro) { create(:macro, account: account, created_by: administrator, updated_by: administrator) }

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        put "/api/v1/accounts/#{account.id}/macros/#{macro.id}"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:params) do
        {
          'name': 'Add label, send message and close the chat'
        }
      end

      it 'Updates the macro' do
        put "/api/v1/accounts/#{account.id}/macros/#{macro.id}",
            params: params,
            headers: administrator.create_new_auth_token

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['name']).to eql(params['name'])
      end

      it 'Unauthorize to update the macro' do
        macro = create(:macro, account: account, created_by: agent, updated_by: agent)

        put "/api/v1/accounts/#{account.id}/macros/#{macro.id}",
            params: params,
            headers: agent_1.create_new_auth_token

        json_response = response.parsed_body

        expect(response).to have_http_status(:unauthorized)
        expect(json_response['error']).to eq('You are not authorized to do this action')
      end

      # A public macro can still point to an agent when an admin who authored it
      # is later changed to the agent role. Public macros should remain
      # admin-managed even when the original author is no longer an admin.
      it 'does not allow agents to update public macros they created' do
        macro = create(:macro, account: account, created_by: agent, updated_by: agent, visibility: :global)

        put "/api/v1/accounts/#{account.id}/macros/#{macro.id}",
            params: params,
            headers: agent.create_new_auth_token

        json_response = response.parsed_body

        expect(response).to have_http_status(:unauthorized)
        expect(json_response['error']).to eq('You are not authorized to do this action')
      end

      it 'allows update with existing blob_id' do
        blob = ActiveStorage::Blob.create_and_upload!(
          io: Rails.root.join('spec/assets/avatar.png').open,
          filename: 'avatar.png',
          content_type: 'image/png'
        )

        macro.update!(actions: [{ 'action_name' => 'send_attachment', 'action_params' => [blob.id] }])
        macro.files.attach(blob)

        put "/api/v1/accounts/#{account.id}/macros/#{macro.id}",
            params: { actions: [{ 'action_name': :send_attachment, 'action_params': [blob.id] }] },
            headers: administrator.create_new_auth_token

        expect(response).to have_http_status(:success)
      end

      it 'returns error for invalid blob_id on update' do
        put "/api/v1/accounts/#{account.id}/macros/#{macro.id}",
            params: { actions: [{ 'action_name': :send_attachment, 'action_params': [999_999] }] },
            headers: administrator.create_new_auth_token

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['error']).to eq(I18n.t('errors.attachments.invalid'))
      end

      it 'allows adding new attachment on update with signed blob_id' do
        blob = ActiveStorage::Blob.create_and_upload!(
          io: Rails.root.join('spec/assets/avatar.png').open,
          filename: 'avatar.png',
          content_type: 'image/png'
        )

        put "/api/v1/accounts/#{account.id}/macros/#{macro.id}",
            params: { actions: [{ 'action_name': :send_attachment, 'action_params': [blob.signed_id] }] },
            headers: administrator.create_new_auth_token

        expect(response).to have_http_status(:success)
        expect(macro.reload.files.count).to eq(1)
      end
    end
  end

  describe 'attachment authorization' do
    let(:blob) { get_blob_for('spec/assets/avatar.png', 'image/png') }
    let(:new_blob) { get_blob_for('spec/assets/avatar.png', 'image/png') }
    let(:foreign_message) { create(:message, :with_attachment) }
    let(:foreign_blob) { foreign_message.attachments.first.file.blob }
    let(:macro) do
      create(:macro, account: account, created_by: agent, updated_by: agent,
                     actions: [{ action_name: 'send_attachment', action_params: [blob.id] }])
    end

    before { macro.files.attach(blob) }

    it 'rejects a foreign raw blob id after an existing attachment without changing the macro' do
      put "/api/v1/accounts/#{account.id}/macros/#{macro.id}",
          params: { actions: [{ action_name: 'send_attachment', action_params: [blob.id, foreign_blob.id] }] },
          headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to eq(I18n.t('errors.attachments.invalid'))
      expect(macro.reload.actions.first['action_params']).to eq([blob.id])
      expect(macro.files.blobs.pluck(:id)).to eq([blob.id])
    end

    it 'rejects a foreign raw blob id after a signed upload when creating a macro' do
      expect do
        post "/api/v1/accounts/#{account.id}/macros",
             params: { name: 'Attachments', visibility: 'personal',
                       actions: [{ action_name: 'send_attachment', action_params: [new_blob.signed_id, foreign_blob.id] }] },
             headers: agent.create_new_auth_token, as: :json
      end.not_to change(Macro, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to eq(I18n.t('errors.attachments.invalid'))
    end

    it 'retains existing attachments and attaches every signed upload in an action' do
      put "/api/v1/accounts/#{account.id}/macros/#{macro.id}",
          params: { actions: [{ action_name: 'send_attachment', action_params: [blob.id, new_blob.signed_id] }] },
          headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:success)
      expect(macro.reload.actions.first['action_params']).to eq([blob.id, new_blob.id])
      expect(macro.files.blobs.pluck(:id)).to contain_exactly(blob.id, new_blob.id)
    end

    it 'rejects attachment actions without any file ids' do
      put "/api/v1/accounts/#{account.id}/macros/#{macro.id}",
          params: { actions: [{ action_name: 'send_attachment', action_params: [] }] },
          headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to eq(I18n.t('errors.attachments.invalid'))
    end
  end

  describe 'GET /api/v1/accounts/{account.id}/macros/{macro.id}' do
    let!(:macro) { create(:macro, account: account, created_by: administrator, updated_by: administrator) }

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v1/accounts/#{account.id}/macros/#{macro.id}"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'fetch the macro' do
        get "/api/v1/accounts/#{account.id}/macros/#{macro.id}",
            headers: administrator.create_new_auth_token

        expect(response).to have_http_status(:success)

        json_response = response.parsed_body

        expect(json_response['payload']['name']).to eql(macro.name)
        expect(json_response['payload']['created_by']['id']).to eql(administrator.id)
      end

      it 'return not_found status when macros not available' do
        get "/api/v1/accounts/#{account.id}/macros/15",
            headers: administrator.create_new_auth_token

        expect(response).to have_http_status(:not_found)
      end

      it 'Unauthorize to fetch other agents private macro' do
        macro = create(:macro, account: account, created_by: agent, updated_by: agent, visibility: :personal)

        get "/api/v1/accounts/#{account.id}/macros/#{macro.id}",
            headers: agent_1.create_new_auth_token

        json_response = response.parsed_body

        expect(response).to have_http_status(:unauthorized)
        expect(json_response['error']).to eq('You are not authorized to do this action')
      end

      it 'authorize to fetch other agents public macro' do
        macro = create(:macro, account: account, created_by: agent, updated_by: agent, visibility: :global)

        get "/api/v1/accounts/#{account.id}/macros/#{macro.id}",
            headers: agent_1.create_new_auth_token

        expect(response).to have_http_status(:success)
      end
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/macros/{macro.id}/execute' do
    let!(:macro) { create(:macro, account: account, created_by: administrator, updated_by: administrator) }
    let(:inbox) { create(:inbox, account: account) }
    let(:contact) { create(:contact, account: account, identifier: '123') }
    let(:conversation) { create(:conversation, inbox: inbox, account: account, status: :open) }
    let(:team) { create(:team, account: account) }
    let(:user_1) { create(:user, role: 0) }

    before do
      create(:team_member, user: user_1, team: team)
      create(:account_user, user: user_1, account: account)
      create(:inbox_member, user: user_1, inbox: inbox)
      macro.update!(actions:
                              [
                                { 'action_name' => 'assign_team', 'action_params' => [team.id] },
                                { 'action_name' => 'add_label', 'action_params' => %w[support priority_customer] },
                                { 'action_name' => 'snooze_conversation' },
                                { 'action_name' => 'assign_agent', 'action_params' => [user_1.id] },
                                { 'action_name' => 'send_message', 'action_params' => ['Send this message.'] },
                                { 'action_name' => 'add_private_note', :action_params => ['We are sending greeting message to customer.'] }
                              ])
    end

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/macros/#{macro.id}/execute"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'returns not found, and runs nothing, when the macro does not exist' do
        expect do
          post "/api/v1/accounts/#{account.id}/macros/0/execute",
               params: { conversation_ids: [conversation.display_id] },
               headers: administrator.create_new_auth_token
        end.not_to have_enqueued_job(MacrosExecutionJob)

        expect(response).to have_http_status(:not_found)
      end

      context 'when the macro waits for silence' do
        before do
          macro.update!(actions: [{ 'action_name' => 'wait_for_silence', 'action_params' => %w[2 hours] },
                                  { 'action_name' => 'resolve_conversation', 'action_params' => [] }])
        end

        def execute
          perform_enqueued_jobs(only: MacrosExecutionJob) do
            post "/api/v1/accounts/#{account.id}/macros/#{macro.id}/execute",
                 params: { conversation_ids: [conversation.display_id] },
                 headers: administrator.create_new_auth_token
          end
          response.parsed_body['already_waiting_conversation_ids']
        end

        it 'starts the wait and tells when it was already waiting' do
          expect(execute).to eq([])
          expect(macro.runs.waiting.count).to eq(1)
          expect(conversation.reload).to be_open

          expect(execute).to eq([conversation.display_id])
          expect(macro.runs.count).to eq(1)
        end
      end

      context 'when execute the macro' do
        it 'send the message with sender' do
          conversation.update!(assignee: administrator)
          expect(conversation.messages).to be_empty

          perform_enqueued_jobs do
            post "/api/v1/accounts/#{account.id}/macros/#{macro.id}/execute",
                 params: { conversation_ids: [conversation.display_id] },
                 headers: administrator.create_new_auth_token
          end

          expect(conversation.messages.chat.last.content).to eq('Send this message.')
          expect(conversation.messages.chat.last.sender).to eq(administrator)
        end

        it 'Assign the agent when he is inbox member' do
          expect(conversation.assignee).to be_nil

          perform_enqueued_jobs do
            post "/api/v1/accounts/#{account.id}/macros/#{macro.id}/execute",
                 params: { conversation_ids: [conversation.display_id] },
                 headers: administrator.create_new_auth_token
          end

          expect(conversation.reload.assignee_id).to eq(user_1.id)
        end

        it 'Assign the agent when he is not inbox member' do
          InboxMember.last.destroy

          expect(conversation.assignee).to be_nil

          perform_enqueued_jobs do
            post "/api/v1/accounts/#{account.id}/macros/#{macro.id}/execute",
                 params: { conversation_ids: [conversation.display_id] },
                 headers: administrator.create_new_auth_token
          end

          expect(conversation.reload.assignee_id).to be_nil
        end

        it 'Assign the labels' do
          expect(conversation.labels).to be_empty

          perform_enqueued_jobs do
            post "/api/v1/accounts/#{account.id}/macros/#{macro.id}/execute",
                 params: { conversation_ids: [conversation.display_id] },
                 headers: administrator.create_new_auth_token
          end

          expect(conversation.reload.label_list).to match_array(%w[support priority_customer])
        end

        it 'Update the status' do
          expect(conversation.reload.status).to eql('open')

          perform_enqueued_jobs do
            post "/api/v1/accounts/#{account.id}/macros/#{macro.id}/execute",
                 params: { conversation_ids: [conversation.display_id] },
                 headers: administrator.create_new_auth_token
          end

          expect(conversation.reload.status).to eql('snoozed')
        end

        it 'Remove selected label' do
          macro.update!(actions: [{ 'action_name' => 'remove_label', 'action_params' => ['support'] }])
          conversation.add_labels(%w[support priority_customer])
          expect(conversation.label_list).to match_array(%w[support priority_customer])

          perform_enqueued_jobs do
            post "/api/v1/accounts/#{account.id}/macros/#{macro.id}/execute",
                 params: { conversation_ids: [conversation.display_id] },
                 headers: administrator.create_new_auth_token
          end

          expect(conversation.reload.label_list).to match_array(%w[priority_customer])
        end

        it 'Adds the private note' do
          expect(conversation.messages).to be_empty

          perform_enqueued_jobs do
            post "/api/v1/accounts/#{account.id}/macros/#{macro.id}/execute",
                 params: { conversation_ids: [conversation.display_id] },
                 headers: administrator.create_new_auth_token
          end

          expect(conversation.messages.last.content).to eq('We are sending greeting message to customer.')
          expect(conversation.messages.last.sender).to eq(administrator)
          expect(conversation.messages.last.private).to be_truthy
        end

        it 'Assign the team if team_ids are present' do
          expect(conversation.team).to be_nil

          perform_enqueued_jobs do
            post "/api/v1/accounts/#{account.id}/macros/#{macro.id}/execute",
                 params: { conversation_ids: [conversation.display_id] },
                 headers: administrator.create_new_auth_token
          end

          expect(conversation.reload.team_id).to eq(team.id)
        end

        it 'Unassign the team' do
          macro.update!(actions: [
                          { 'action_name' => 'remove_assigned_team' }
                        ])
          conversation.update!(team_id: team.id)
          expect(conversation.reload.team).not_to be_nil

          perform_enqueued_jobs do
            post "/api/v1/accounts/#{account.id}/macros/#{macro.id}/execute",
                 params: { conversation_ids: [conversation.display_id] },
                 headers: administrator.create_new_auth_token
          end

          expect(conversation.reload.team_id).to be_nil
        end

        it 'Unassign the agent' do
          macro.update!(actions: [
                          { 'action_name' => 'remove_assigned_agent' }
                        ])
          conversation.update!(assignee: user_1)
          expect(conversation.reload.assignee).to be_present

          perform_enqueued_jobs do
            post "/api/v1/accounts/#{account.id}/macros/#{macro.id}/execute",
                 params: { conversation_ids: [conversation.display_id] },
                 headers: administrator.create_new_auth_token
          end

          expect(conversation.reload.assignee).to be_nil
        end
      end
    end
  end

  describe 'DELETE /api/v1/accounts/{account.id}/macros/{macro.id}' do
    let!(:macro) { create(:macro, account: account, created_by: administrator, updated_by: administrator) }

    context 'when it is an authenticated user' do
      it 'Deletes the macro' do
        delete "/api/v1/accounts/#{account.id}/macros/#{macro.id}",
               headers: administrator.create_new_auth_token

        expect(response).to have_http_status(:success)
      end

      it 'deletes the orphan public record with admin credentials' do
        macro = create(:macro, account: account, created_by: agent, updated_by: agent, visibility: :global)

        expect(macro.created_by).to eq(agent)

        agent.destroy!

        expect(macro.reload.created_by).to be_nil

        delete "/api/v1/accounts/#{account.id}/macros/#{macro.id}",
               headers: administrator.create_new_auth_token

        expect(response).to have_http_status(:success)
      end

      it 'can not delete orphan public record with agent credentials' do
        macro = create(:macro, account: account, created_by: agent, updated_by: agent, visibility: :global)

        expect(macro.created_by).to eq(agent)

        agent.destroy!

        expect(macro.reload.created_by).to be_nil

        delete "/api/v1/accounts/#{account.id}/macros/#{macro.id}",
               headers: agent_1.create_new_auth_token

        json_response = response.parsed_body

        expect(response).to have_http_status(:unauthorized)
        expect(json_response['error']).to eq('You are not authorized to do this action')
      end

      # A public macro can still point to an agent when an admin who authored it
      # is later changed to the agent role. Public macros should remain
      # admin-managed even when the original author is no longer an admin.
      it 'does not allow agents to delete public macros they created' do
        macro = create(:macro, account: account, created_by: agent, updated_by: agent, visibility: :global)

        delete "/api/v1/accounts/#{account.id}/macros/#{macro.id}",
               headers: agent.create_new_auth_token

        json_response = response.parsed_body

        expect(response).to have_http_status(:unauthorized)
        expect(json_response['error']).to eq('You are not authorized to do this action')
      end

      it 'Unauthorize to delete the macro' do
        macro = create(:macro, account: account, created_by: agent, updated_by: agent)

        delete "/api/v1/accounts/#{account.id}/macros/#{macro.id}",
               headers: agent_1.create_new_auth_token

        json_response = response.parsed_body

        expect(response).to have_http_status(:unauthorized)
        expect(json_response['error']).to eq('You are not authorized to do this action')
      end
    end
  end

  describe 'shortcut' do
    let(:url) { "/api/v1/accounts/#{account.id}/macros" }
    let(:actions) { [{ action_name: :resolve_conversation }] }

    it 'is saved, changed and removed with the macro, and listed with it' do
      post url, params: { name: 'Encerramento', short_code: ' fim ', visibility: 'global', actions: actions },
                headers: administrator.create_new_auth_token, as: :json
      expect(response).to have_http_status(:success)
      macro = account.macros.find(response.parsed_body['payload']['id'])
      expect(macro.short_code).to eq('fim')

      put "#{url}/#{macro.id}", params: { short_code: 'encerrar', visibility: 'global' }, headers: administrator.create_new_auth_token, as: :json
      expect(response.parsed_body['payload']['short_code']).to eq('encerrar')

      get url, headers: agent.create_new_auth_token
      listed = response.parsed_body['payload'].find { |item| item['id'] == macro.id }
      expect(listed['short_code']).to eq('encerrar')

      put "#{url}/#{macro.id}", params: { short_code: '', visibility: 'global' }, headers: administrator.create_new_auth_token, as: :json
      expect(macro.reload.short_code).to be_nil
    end

    it 'leaves the macros without one as they are' do
      get url, headers: administrator.create_new_auth_token

      expect(response.parsed_body['payload'].pluck('short_code').uniq).to eq([nil])
    end

    it 'says in the language of the account when another macro already uses it, even a private one of someone else' do
      account.update!(locale: 'pt_BR')
      create(:macro, account: account, created_by: agent_1, updated_by: agent_1, visibility: :personal, short_code: 'fim')

      post url, params: { name: 'Minha', short_code: 'FIM', actions: actions }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq('Outra macro desta conta já usa este atalho.')
      expect(response.parsed_body['error']['short_code']).to eq(['Outra macro desta conta já usa este atalho.'])
      expect(account.macros.where(name: 'Minha')).to be_empty
    end

    it 'refuses a change to a shortcut that is taken and keeps the old one' do
      create(:macro, account: account, created_by: administrator, updated_by: administrator, visibility: :global, short_code: 'fim')
      own = create(:macro, account: account, created_by: agent, updated_by: agent, visibility: :personal, short_code: 'meu')

      put "#{url}/#{own.id}", params: { short_code: 'Fim', visibility: 'personal' }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq(I18n.t('macros.short_code.taken'))
      expect(own.reload.short_code).to eq('meu')
    end

    it 'does not show the private macro of someone else, shortcut included' do
      hidden = create(:macro, account: account, created_by: agent_1, updated_by: agent_1, visibility: :personal, short_code: 'oculta')

      get url, headers: agent.create_new_auth_token

      expect(response.parsed_body['payload'].pluck('id')).not_to include(hidden.id)
    end
  end
end
