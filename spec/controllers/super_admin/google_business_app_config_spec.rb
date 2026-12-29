require 'rails_helper'

RSpec.describe 'Super Admin Google Business settings', type: :request do
  before { sign_in(create(:super_admin), scope: :super_admin) }

  it 'shows the return address with a copy button and the steps for Google on the Google page' do
    with_modified_env FRONTEND_URL: 'https://chat.example.test' do
      get '/super_admin/app_config?config=google'
    end

    expect(response).to have_http_status(:success)
    page = Nokogiri::HTML(response.body)
    expect(page.at_css('#google-business-callback-url').text).to eq('https://chat.example.test/google_business/callback')
    expect(page.at_css('[data-copy-source="google-business-callback-url"]')).to be_present
    expect(page.css('[data-google-business] li').map(&:text)).to eq(I18n.t('super_admin.google_business.steps'))
  end

  it 'names the APIs and the permission the login uses, in both languages' do
    %i[en pt_BR].each do |locale|
      steps = I18n.t('super_admin.google_business.steps', locale: locale).join(' ')

      expect(steps).to include(GoogleBusiness::Login::SCOPE, *GoogleBusiness::Refusal::API_NAMES.values)
    end
  end

  it 'stays off the other settings pages' do
    get '/super_admin/app_config?config=whatsapp_embedded'

    expect(response.body).not_to include('data-google-business')
  end
end
