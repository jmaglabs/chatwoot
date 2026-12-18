# "External contact lookup": the account asks its own system who a contact is.
#
# - show / update / regenerate_token / test: administrators only. Only these return the
#   endpoint URL and the access token.
# - lookup: any user who can see the conversation. Returns the answer of the external system
#   and the system name, never the URL or the token.
class Api::V1::Accounts::Integrations::ExternalContactLookupController < Api::V1::Accounts::Integrations::BaseController
  APP_ID = Integrations::ExternalContactLookup::Lookup::APP_ID

  requires_account_module :external_contact_lookup
  before_action :check_admin_authorization?, except: [:lookup]
  before_action :ensure_encryption_configured, only: [:update, :regenerate_token, :test]
  before_action :fetch_hook!, only: [:regenerate_token, :test]

  def show
    render json: settings_payload(hook)
  end

  def update
    record = hook || Current.account.hooks.new(app_id: APP_ID)
    attrs = update_params
    record.settings = { 'system_name' => attrs[:system_name].to_s.strip, 'endpoint_url' => attrs[:endpoint_url].to_s.strip }
    record.status = ActiveModel::Type::Boolean.new.cast(attrs[:enabled]) ? 'enabled' : 'disabled'
    record.save!
    render json: settings_payload(record)
  end

  def regenerate_token
    @hook.regenerate_access_token
    render json: settings_payload(@hook.reload)
  end

  def test
    params_for_test = test_query_params
    return render_test_error(params_for_test) if params_for_test.is_a?(Symbol)

    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    outcome = Integrations::ExternalContactLookup::Lookup.fetch(@hook, params_for_test)
    render json: outcome.as_json.merge(
      sent_params: params_for_test.keys,
      duration_ms: ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round
    )
  end

  def lookup
    conversation = find_conversation
    return if performed?

    authorize conversation, :show?
    enabled_hook = active_hook
    return head :not_found if enabled_hook.nil?

    outcome = Integrations::ExternalContactLookup::Lookup.new(hook: enabled_hook, contact: conversation.contact)
                                                         .perform(refresh: ActiveModel::Type::Boolean.new.cast(params[:refresh]))
    render json: outcome.as_json.except(:warnings, :http_status).merge(
      system_name: enabled_hook.settings['system_name'],
      conversation_id: conversation.display_id,
      contact_id: conversation.contact_id
    )
  end

  private

  def hook
    @hook ||= Current.account.hooks.find_by(app_id: APP_ID)
  end

  def fetch_hook!
    head :not_found if hook.nil?
  end

  def active_hook
    return unless Integrations::ExternalContactLookup.available?

    Current.account.hooks.find_by(app_id: APP_ID, status: :enabled)
  end

  def ensure_encryption_configured
    return if Integrations::ExternalContactLookup.available?

    render json: { error: 'encryption_unavailable', message: I18n.t('errors.external_contact_lookup.encryption_unavailable') },
           status: :unprocessable_entity
  end

  def find_conversation
    conversation_id = params.require(:conversation_id)
    unless conversation_id.is_a?(String) && conversation_id.match?(/\A[1-9]\d*\z/)
      return render_could_not_create_error('conversation_id must be a positive integer')
    end

    Current.account.conversations.find_by!(display_id: conversation_id)
  end

  def update_params
    params.require(:external_contact_lookup).permit(:enabled, :system_name, :endpoint_url)
  end

  def settings_payload(record)
    {
      available: Integrations::ExternalContactLookup.available?,
      configured: record.present?,
      enabled: record.present? && record.enabled?,
      system_name: record&.settings&.dig('system_name'),
      endpoint_url: record&.settings&.dig('endpoint_url'),
      access_token: (record.access_token if record.present? && Integrations::ExternalContactLookup.available?),
      updated_at: record&.updated_at
    }
  end

  # Returns the query params, or a symbol with the reason they are not usable.
  def test_query_params
    raw = params.fetch(:lookup_test, {}).permit(:phone, :email, :identifier)
    phone = normalize_phone(raw[:phone])
    return :invalid_phone if raw[:phone].present? && phone.nil?

    email = raw[:email].to_s.strip.presence
    return :invalid_email if email.present? && !email.match?(URI::MailTo::EMAIL_REGEXP)

    result = { phone: phone, email: email, identifier: raw[:identifier].to_s.strip.presence&.first(255) }.compact
    result.presence || :missing_test_data
  end

  def normalize_phone(value)
    return if value.blank?

    digits = value.to_s.gsub(/[^\d+]/, '')
    digits = "+#{digits}" unless digits.start_with?('+')
    digits.match?(Integrations::ExternalContactLookup::Lookup::E164) ? digits : nil
  end

  def render_test_error(code)
    render json: { error: code.to_s }, status: :unprocessable_entity
  end
end
