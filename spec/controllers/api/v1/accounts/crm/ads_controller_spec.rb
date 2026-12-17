require 'rails_helper'

RSpec.describe 'CRM ads API', type: :request do
  include_context 'with crm funnel users'

  let(:path) { "#{crm_path}/ads" }
  let!(:ad) do
    CrmAd.create!(account: account, source_id: '777001', headline: 'Anúncio fictício', platform: 'facebook',
                  thumbnail_url: 'https://app.example.com/copia.jpg', first_seen_at: 2.days.ago, last_seen_at: 1.day.ago)
  end
  let!(:old_ad) { CrmAd.create!(account: account, source_id: '777002', first_seen_at: 60.days.ago, last_seen_at: 60.days.ago) }
  let(:contact) { create(:contact, account: account, name: 'Cliente Teste') }
  let(:conversation) { create(:conversation, account: account, contact: contact) }

  before do
    ad.clicks.create!(account: account, conversation: conversation, contact: contact, clicked_at: 1.day.ago)
    create(:crm_lead_mark, account: account, contact: contact)
    CrmAd.create!(account: create(:account), source_id: '777001', first_seen_at: 1.day.ago, last_seen_at: 1.day.ago)
  end

  it 'lists the ads of the account with their results' do
    get path, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    body = response.parsed_body
    expect(body['payload'].pluck('source_id')).to eq(%w[777001 777002])
    expect(body['payload'].first).to include('headline' => 'Anúncio fictício', 'picture_url' => 'https://app.example.com/copia.jpg',
                                             'metrics' => include('clicks' => 1, 'contacts' => 1, 'leads' => 1))
    expect(body['totals']).to include('ads' => 2, 'clicks' => 1)
  end

  it 'keeps to the period asked' do
    get path, params: { days: 30 }, headers: admin.create_new_auth_token

    expect(response.parsed_body['payload'].pluck('source_id')).to eq(%w[777001])
    expect(response.parsed_body['totals']).to include('ads' => 1)
  end

  it 'shows one ad with its days and the last clicks' do
    get "#{path}/#{ad.id}", params: { time_zone: 'America/Sao_Paulo' }, headers: admin.create_new_auth_token

    expect(response).to have_http_status(:ok)
    body = response.parsed_body
    expect(body['daily'].size).to eq(30)
    expect(body['clicks'].first).to include('contact_name' => 'Cliente Teste', 'conversation_id' => conversation.display_id, 'lead' => true)
  end

  it 'is refused to agents and to other accounts' do
    get path, headers: member.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)

    get "#{path}/#{CrmAd.where.not(account_id: account.id).first.id}", headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
  end
end
