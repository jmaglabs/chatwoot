# Super Admin > Settings > WhatsApp: one card per WhatsApp provider. The cards only link to the
# existing app config pages (whatsapp_embedded, waha); this page stores nothing itself.
class SuperAdmin::WhatsappProvidersController < SuperAdmin::ApplicationController
  def show
    @providers = SuperAdmin::WhatsappProvidersHelper.providers
  end
end
