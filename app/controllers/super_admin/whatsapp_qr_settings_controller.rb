# Super Admin > Settings > WhatsApp > Evolution API, Uazapi or Z-API: on/off, server URL and key of
# one QR provider (Whatsapp::Qr::Settings). The saved key never goes back to the browser, only its
# last 4 characters.
class SuperAdmin::WhatsappQrSettingsController < SuperAdmin::ApplicationController
  before_action :set_provider

  def show
    @settings = Whatsapp::Qr::Settings.for(@provider)
  end

  def update
    @settings = Whatsapp::Qr::Settings.from_form(@provider, settings_params)
    return redirect_to(super_admin_whatsapp_qr_settings_path(@provider), notice: t('super_admin.whatsapp_qr.saved')) if @settings.save

    render :show, status: :unprocessable_content
  end

  # Checks the URL and key on the screen (or the saved key when the field is blank) without saving them.
  def test
    @settings = Whatsapp::Qr::Settings.from_form(@provider, settings_params)
    @settings.enabled = true
    return render(:show, status: :unprocessable_content) if @settings.invalid?

    redirect_with_test_result(:notice, 'success', details: @adapter.test_connection(@settings))
  rescue Whatsapp::Qr::Client::Error => e
    redirect_with_test_result(:alert, 'failure', error: e.message)
  end

  private

  def set_provider
    @provider = params[:provider].to_s
    raise ActionController::RoutingError, 'Not Found' unless Whatsapp::Qr::Providers.qr?(@provider)

    @adapter = Whatsapp::Qr::Providers.adapter_class(@provider)
  end

  def settings_params
    params.fetch(:whatsapp_qr, ActionController::Parameters.new).permit(:enabled, :api_url, :api_key)
  end

  # The flash partial renders HTML, and these texts come from the tested server: escape them.
  def redirect_with_test_result(type, key, **texts)
    message = t("super_admin.whatsapp_qr.test.#{key}", provider: @adapter.label, **texts.transform_values { |text| ERB::Util.html_escape(text) })
    redirect_to super_admin_whatsapp_qr_settings_path(@provider), flash: { type => message }
  end
end
