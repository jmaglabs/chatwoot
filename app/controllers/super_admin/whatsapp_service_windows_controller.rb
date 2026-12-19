# Super Admin > Settings > WhatsApp window. Four views of the same address:
#   settings       the choices, inside Meta's limits (Whatsapp::ServiceWindow::Policy)
#   calls          every WhatsApp call and what it did to the window
#   conversations  the window of one conversation and which conditions it met
#   history        who changed the settings, when, from what to what and why
class SuperAdmin::WhatsappServiceWindowsController < SuperAdmin::ApplicationController
  VIEWS = %w[settings calls conversations history].freeze
  PER_PAGE = 50

  def show
    @view = params[:view].presence_in(VIEWS) || 'settings'
    send("load_#{@view}")
  end

  def update
    change = Whatsapp::ServiceWindow::SettingsChange.new(current_super_admin, request.remote_ip)
    return restore(change) if params[:restore_defaults].present?

    if change.save(settings_params, reason: params[:reason])
      redirect_to super_admin_whatsapp_service_window_path, notice: t(change.changed? ? '.saved' : '.unchanged')
    else
      @view = 'settings'
      load_settings(errors: change.errors, typed: settings_params)
      render :show, status: :unprocessable_content
    end
  end

  private

  def settings_params
    raw = params[:settings]
    return {} unless raw.respond_to?(:permit)

    events = raw[:events].respond_to?(:keys) ? raw[:events].keys : []
    raw.permit(*Whatsapp::ServiceWindow::Settings::SWITCHES, :standard_hours, :free_entry_point_hours, :missing_time, events: events).to_h
  end

  def restore(change)
    change.restore_defaults(reason: params[:reason])
    redirect_to super_admin_whatsapp_service_window_path, notice: t(change.changed? ? '.restored' : '.already_default')
  end

  # Read from the database, not from the cache: right after saving, the page has to show what was saved.
  def load_settings(errors: {}, typed: {})
    @settings = Whatsapp::ServiceWindow::Settings.new(InstallationConfig.find_by(name: Whatsapp::ServiceWindow::Settings::CONFIG_NAME)&.value)
    @errors = errors
    @typed = typed
  end

  def load_calls
    @events = WhatsappServiceWindowEvent.calls.recent.includes(:conversation).page(params[:page]).per(PER_PAGE)
  end

  def load_conversations
    return if params[:conversation].blank? || params[:account].blank?

    @searched = true
    @conversation = Conversation.find_by(account_id: params[:account].to_s, display_id: params[:conversation].to_s)
    return unless @conversation && Whatsapp::ServiceWindow::State.applicable?(@conversation.inbox)

    @state = Whatsapp::ServiceWindow::State.new(@conversation)
    @window = @conversation.contact_inbox&.whatsapp_service_window
    @events = WhatsappServiceWindowEvent.where(contact_inbox_id: @conversation.contact_inbox_id).recent.limit(PER_PAGE)
  end

  def load_history
    @changes = Whatsapp::ServiceWindow::SettingsChange.history.page(params[:page]).per(PER_PAGE)
  end
end
