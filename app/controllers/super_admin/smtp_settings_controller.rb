# Super Admin > Settings > System email (SMTP). The saved password is never sent back to the browser.
class SuperAdmin::SmtpSettingsController < SuperAdmin::ApplicationController
  before_action :set_saved, only: [:show, :update]

  def show
    @smtp = @saved || InstallationSmtpSettings.new
  end

  def update
    @smtp = InstallationSmtpSettings.from_form(smtp_params)
    return redirect_to(super_admin_smtp_settings_path, notice: t('super_admin.smtp.update.saved')) if @smtp.save

    render :show, status: :unprocessable_content
  end

  def destroy
    InstallationSmtpSettings.clear!
    redirect_to super_admin_smtp_settings_path, notice: t("super_admin.smtp.destroy.removed_#{InstallationSmtpSettings.source}")
  end

  # Answers the test card in the page, which posts what is on the screen so nothing has to be saved first.
  def send_test
    recipient = params[:recipient].to_s.strip
    return render_test_error(t('super_admin.smtp.errors.recipient_invalid')) unless recipient.match?(URI::MailTo::EMAIL_REGEXP)

    params[:source] == 'stack' ? test_stack(recipient) : test_screen(recipient)
  end

  private

  def set_saved
    @saved = InstallationSmtpSettings.current
  end

  def smtp_params
    params.permit(smtp: [*InstallationSmtpSettings::STORED_ATTRIBUTES, :password])[:smtp] || {}
  end

  def test_stack(recipient)
    return render_test_error(t('super_admin.smtp.errors.stack_missing')) unless InstallationSmtpSettings.stack_configured?

    render_test_result SuperAdmin::SmtpTestService.for_stack(recipient).perform, recipient
  end

  def test_screen(recipient)
    settings = InstallationSmtpSettings.from_form(smtp_params)
    return render_test_error(settings.errors.map(&:message).uniq.join(' ')) if settings.invalid?

    render_test_result SuperAdmin::SmtpTestService.for_settings(settings, recipient).perform, recipient
  end

  def render_test_result(result, recipient)
    return render_test_error(t("super_admin.smtp.test.errors.#{result.error}"), result.detail) unless result.success?

    render json: { ok: true, message: t('super_admin.smtp.test.success', recipient: recipient) }
  end

  def render_test_error(message, detail = nil)
    detail = t('super_admin.smtp.test.server_reply', reply: detail) if detail
    render json: { ok: false, message: message, detail: detail }
  end
end
