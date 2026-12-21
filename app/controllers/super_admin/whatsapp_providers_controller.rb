# Super Admin > Settings > WhatsApp: one card per WhatsApp provider. The cards only link to the
# provider pages (app configs whatsapp_embedded and waha, Whatsapp::Qr settings); this page stores nothing itself.
class SuperAdmin::WhatsappProvidersController < SuperAdmin::ApplicationController
  def show
    @providers = SuperAdmin::WhatsappProvidersHelper.providers
  end
end
