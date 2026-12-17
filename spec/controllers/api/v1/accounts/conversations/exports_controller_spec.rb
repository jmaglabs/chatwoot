require 'rails_helper'

RSpec.describe 'Conversation exports API', type: :request do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:outsider) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/exports" }

  before { create(:inbox_member, inbox: conversation.inbox, user: agent) }

  describe 'POST /exports' do
    it 'creates the export, queues the PDF and writes the audit log' do
      expect do
        post path, params: { include_private: true, since: '2026-12-01T03:00:00Z', time_zone: 'America/Sao_Paulo' },
                   headers: agent.create_new_auth_token, as: :json
      end.to have_enqueued_job(ConversationExports::GenerateJob)

      expect(response).to have_http_status(:ok)
      export = conversation.exports.last
      expect(response.parsed_body).to include('id' => export.id, 'status' => 'pending', 'include_private' => true,
                                              'since' => '2026-12-01T03:00:00Z', 'time_zone' => 'America/Sao_Paulo')
      expect(export.user).to eq(agent)
      audit = Audited::Audit.where(auditable: conversation, action: 'export_pdf').last
      expect(audit.user).to eq(agent)
      expect(audit.audited_changes).to include('export_id' => export.id, 'include_private' => true)
    end

    it 'returns the running export instead of queuing the same one twice' do
      post path, params: { include_private: false }, headers: agent.create_new_auth_token, as: :json
      expect do
        post path, params: { include_private: false }, headers: agent.create_new_auth_token, as: :json
      end.not_to have_enqueued_job(ConversationExports::GenerateJob)

      expect(conversation.exports.count).to eq(1)
    end

    it 'allows administrators' do
      post path, params: {}, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
    end

    it 'rejects agents without access to the inbox' do
      post path, params: {}, headers: outsider.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(conversation.exports).to be_empty
    end

    it 'rejects bots' do
      bot = create(:agent_bot, account: account)
      create(:agent_bot_inbox, inbox: conversation.inbox, agent_bot: bot)
      post path, params: {}, headers: { api_access_token: bot.access_token.token }, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'rejects an invalid date' do
      post path, params: { since: 'ontem' }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:bad_request)
    end
  end

  describe 'GET /exports' do
    it 'lists the exports of the conversation, newest first' do
      older = conversation.exports.create!(account: account, user: agent, created_at: 1.hour.ago)
      newer = conversation.exports.create!(account: account, user: admin)
      other = create(:conversation, account: account, inbox: conversation.inbox)
      other.exports.create!(account: account, user: agent)

      get path, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['payload'].pluck('id')).to eq([newer.id, older.id])
      expect(response.parsed_body['payload'].first['user']).to include('id' => admin.id)
    end

    it 'rejects agents without access to the inbox' do
      get path, headers: outsider.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'GET /exports/:id/download' do
    let(:export) { conversation.exports.create!(account: account, user: agent) }

    it 'returns a short-lived link and audits the download' do
      export.file.attach(io: StringIO.new('%PDF-1.4 teste'), filename: export.filename, content_type: 'application/pdf')
      export.update!(status: :completed, file_sha256: 'a' * 64)

      get "#{path}/#{export.id}/download", headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['download_url']).to be_present
      expect(response.parsed_body['filename']).to eq("conversa-#{conversation.display_id}-exportacao-#{export.id}.pdf")
      audit = Audited::Audit.where(auditable: conversation, action: 'export_download').last
      expect(audit.audited_changes).to include('export_id' => export.id, 'file_sha256' => 'a' * 64)
    end

    it 'returns not found while the PDF is not ready' do
      get "#{path}/#{export.id}/download", headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end

    it 'does not open exports of another conversation' do
      other = create(:conversation, account: account, inbox: conversation.inbox)
      foreign = other.exports.create!(account: account, user: agent)

      get "#{path}/#{foreign.id}/download", headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end
  end
end
