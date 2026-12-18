require 'rails_helper'

RSpec.describe 'CRM ad report API', type: :request do
  include_context 'with crm funnel users'

  let(:path) { "#{crm_path}/ad_report" }
  let(:ad_account) { create(:crm_ad_account, account: account) }

  before do
    create(:crm_ad_spend, ad_account: ad_account, external_ad_id: '555', ad_name: '=Fórmula', spend: 12.5, date: Date.current - 1)
  end

  it 'gives the report of the period to administrators' do
    get path, params: { days: 7 }, headers: admin.create_new_auth_token

    expect(response).to have_http_status(:ok)
    body = response.parsed_body
    expect(body['totals']).to include('spend' => 12.5, 'conversations' => 0, 'return' => 0.0)
    expect(body['daily'].size).to eq(7)
  end

  it 'exports one row per ad, safe for spreadsheets' do
    account.update!(locale: 'pt_BR')

    get "#{path}.csv", headers: admin.create_new_auth_token

    expect(response.media_type).to eq('text/csv')
    lines = CSV.parse(response.body.force_encoding('UTF-8').delete_prefix("\uFEFF"))
    expect(lines.first).to start_with('Campanha', 'Conjunto', 'Anúncio', 'ID do anúncio', 'Moeda', 'Gasto')
    expect(lines.second).to start_with('Campanha de teste', 'Conjunto de teste', "'=Fórmula", '555', 'BRL', '12.5')
  end

  it 'never gives the money to anybody else, on the screen or in the file' do
    [path, "#{path}.csv"].each do |url|
      get url, headers: member.create_new_auth_token

      expect(response).to have_http_status(:unauthorized)
      expect(response.body).not_to include('12.5')
    end
  end

  it 'is refused when the ads module is off' do
    account.disable_features!('crm_ads')

    get path, headers: admin.create_new_auth_token

    expect(response).not_to have_http_status(:ok)
  end
end
