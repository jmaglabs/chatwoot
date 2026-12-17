require 'rails_helper'

RSpec.describe 'Super Admin settings API', type: :request do
  let(:super_admin) { create(:super_admin) }

  describe 'GET /super_admin/settings/refresh' do
    before { sign_in(super_admin, scope: :super_admin) }

    it 'confirms the refresh when hub was reached' do
      allow(Internal::CheckNewVersionsJob).to receive(:perform_now).with(refresh_billing: true).and_return(true)

      get '/super_admin/settings/refresh'

      expect(response).to redirect_to(super_admin_settings_path)
      expect(flash[:notice]).to eq(I18n.t('super_admin.settings.refresh_succeeded'))
    end

    it 'says hub could not be reached when the sync failed' do
      allow(Internal::CheckNewVersionsJob).to receive(:perform_now).with(refresh_billing: true).and_return(false)

      get '/super_admin/settings/refresh'

      expect(response).to redirect_to(super_admin_settings_path)
      expect(flash[:alert]).to eq(I18n.t('super_admin.settings.refresh_failed'))
      expect(flash[:notice]).to be_nil
    end
  end

  describe 'GET /super_admin/settings' do
    before { sign_in(super_admin, scope: :super_admin) }

    it 'shows only the features that have something to configure, without the "Included" section' do
      get super_admin_settings_path

      expect(response).to have_http_status(:success)
      page = Nokogiri::HTML(response.body)
      headings = page.css('h2').map { |heading| heading.text.strip }
      expect(headings).to include(I18n.t('super_admin.settings.configure'))
      expect(headings).not_to include(I18n.t('super_admin.settings.included'))

      cards = page.css('[data-filter-item]').map { |card| card.at_css('.text-heading-3')&.text&.strip }
      included = SuperAdmin::FeaturesHelper.available_features.select { |_key, attrs| attrs[:enabled] && attrs[:config_key].blank? }
      expect(included).not_to be_empty
      # The WhatsApp channel shares its name with the WhatsApp settings card, which stays.
      expect(cards).not_to include(*(included.values.pluck(:name) - [I18n.t('super_admin.whatsapp_providers.title')]))
      expect(page.css('[data-filter-item]')).to all(satisfy { |card| card.name == 'a' })
      expect(cards).to include(I18n.t('super_admin.whatsapp_providers.title'), 'Slack')
    end
  end
end
