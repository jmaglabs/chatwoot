require 'rails_helper'

RSpec.describe 'CRM send settings API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:url) { "/api/v1/accounts/#{account.id}/crm/send_settings" }
  let(:now) { Time.utc(2026, 12, 16, 12, 0, 0) }

  around { |example| travel_to(now) { example.run } }

  describe 'GET' do
    it 'shows the defaults without saving a row' do
      get url, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include(
        'opt_out_keywords' => %w[SAIR PARAR STOP CANCELAR], 'default_keywords' => %w[SAIR PARAR STOP CANCELAR],
        'opt_out_enabled' => true, 'paused' => false, 'paused_at' => nil, 'paused_by' => nil, 'pause_reason' => nil,
        'queued_count' => 0, 'opted_out_count' => 0
      )
      expect(CrmSendSetting.count).to eq(0)
    end

    it 'counts queued bubbles and opted-out contacts of the account only' do
      conversation = create(:conversation, account: account)
      create(:crm_outbound_message, conversation: conversation)
      create(:crm_outbound_message, conversation: conversation, status: :sent, sent_at: now)
      create(:crm_outbound_message)
      CrmContactOptOut.mark!(conversation.contact, reason: 'manual')

      get url, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to include('queued_count' => 1, 'opted_out_count' => 1)
    end

    it 'is only for administrators' do
      get url, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'refuses users of another account and anonymous users' do
      other_admin = create(:user, account: create(:account), role: :administrator)

      get url, headers: other_admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      get url, as: :json
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'PATCH' do
    it 'saves keywords and the detection switch' do
      patch url, params: { crm_send_settings: { opt_out_keywords: ['sair', ' descadastrar '], opt_out_enabled: false } },
                 headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('opt_out_keywords' => %w[SAIR DESCADASTRAR], 'opt_out_enabled' => false, 'paused' => false)
      expect(CrmSendSetting.find_by(account_id: account.id)).to have_attributes(opt_out_keywords: %w[SAIR DESCADASTRAR], opt_out_enabled: false)
    end

    it 'accepts an empty keyword list' do
      patch url, params: { crm_send_settings: { opt_out_keywords: [] } }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['opt_out_keywords']).to eq([])
    end

    it 'pauses recording who and when, then resumes' do
      patch url, params: { crm_send_settings: { paused: true, pause_reason: 'Mensagem com erro' } },
                 headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include(
        'paused' => true, 'paused_at' => now.iso8601, 'pause_reason' => 'Mensagem com erro',
        'paused_by' => { 'id' => admin.id, 'name' => admin.name }
      )
      expect(CrmSendSetting.paused?(account)).to be(true)

      patch url, params: { crm_send_settings: { paused: false } }, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to include('paused' => false, 'paused_at' => nil, 'paused_by' => nil, 'pause_reason' => nil)
      expect(CrmSendSetting.paused?(account)).to be(false)
    end

    it 'updates only the reason while paused' do
      create(:crm_send_setting, account: account, paused: true, paused_at: now - 1.hour, paused_by: admin, pause_reason: 'Antigo')

      patch url, params: { crm_send_settings: { pause_reason: 'Novo' } }, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to include('paused' => true, 'pause_reason' => 'Novo', 'paused_at' => (now - 1.hour).iso8601)
    end

    it 'returns the validation message' do
      patch url, params: { crm_send_settings: { opt_out_keywords: ['???'] } }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['attributes']).to eq(['opt_out_keywords'])
      expect(response.parsed_body['message']).to be_present
    end

    it 'is only for administrators' do
      patch url, params: { crm_send_settings: { paused: true } }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(CrmSendSetting.paused?(account)).to be(false)
    end

    it 'refuses users of another account' do
      other_admin = create(:user, account: create(:account), role: :administrator)

      patch url, params: { crm_send_settings: { paused: true } }, headers: other_admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(CrmSendSetting.paused?(account)).to be(false)
    end
  end
end
