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
    it 'shows administrators every export of the conversation, newest first' do
      older = conversation.exports.create!(account: account, user: agent, created_at: 1.hour.ago)
      newer = conversation.exports.create!(account: account, user: admin)
      other = create(:conversation, account: account, inbox: conversation.inbox)
      other.exports.create!(account: account, user: agent)

      get path, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['payload'].pluck('id')).to eq([newer.id, older.id])
      expect(response.parsed_body['payload'].first['user']).to include('id' => admin.id)
    end

    it 'shows agents only their own exports' do
      own = conversation.exports.create!(account: account, user: agent)
      conversation.exports.create!(account: account, user: admin)

      get path, headers: agent.create_new_auth_token, as: :json

      expect(response.parsed_body['payload'].pluck('id')).to eq([own.id])
    end

    it 'shows a completed export past its date as expired' do
      conversation.exports.create!(account: account, user: agent, status: :completed, expires_at: 1.minute.ago)

      get path, headers: agent.create_new_auth_token, as: :json

      expect(response.parsed_body['payload'].first).to include('status' => 'expired', 'downloadable' => false)
    end

    it 'rejects agents without access to the inbox' do
      get path, headers: outsider.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'GET /exports/:id/download' do
    let(:export) { conversation.exports.create!(account: account, user: agent) }

    def complete(record, expires_at: 1.day.from_now)
      record.file.attach(io: StringIO.new('%PDF-1.4 teste'), filename: record.filename, content_type: 'application/pdf')
      record.update!(status: :completed, file_sha256: 'a' * 64, expires_at: expires_at)
    end

    it 'sends the PDF inline and without cache' do
      complete(export)

      get "#{path}/#{export.id}/download", headers: agent.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.body).to eq('%PDF-1.4 teste')
      expect(response.media_type).to eq('application/pdf')
      expect(response.headers['Content-Disposition']).to start_with('inline')
      expect(response.headers['Content-Disposition']).to include("conversa-#{conversation.display_id}-exportacao-#{export.id}.pdf")
      expect(response.headers['Cache-Control']).to include('no-store')
    end

    it 'records who downloaded' do
      complete(export)

      get "#{path}/#{export.id}/download", headers: agent.create_new_auth_token

      audit = Audited::Audit.where(auditable: conversation, action: 'export_download').last
      expect(audit.user).to eq(agent)
      expect(audit.audited_changes).to include('export_id' => export.id, 'file_sha256' => 'a' * 64)
    end

    it 'refuses a file past its date even before the cleanup runs' do
      complete(export, expires_at: 1.minute.ago)

      get "#{path}/#{export.id}/download", headers: agent.create_new_auth_token

      expect(response).to have_http_status(:gone)
      expect(Audited::Audit.where(auditable: conversation, action: 'export_download')).to be_empty
    end

    it "does not open another agent's export" do
      mine = conversation.exports.create!(account: account, user: admin)
      complete(mine)

      get "#{path}/#{mine.id}/download", headers: agent.create_new_auth_token

      expect(response).to have_http_status(:not_found)
    end

    it 'lets administrators open any export of the conversation' do
      complete(export)

      get "#{path}/#{export.id}/download", headers: admin.create_new_auth_token

      expect(response).to have_http_status(:ok)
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
