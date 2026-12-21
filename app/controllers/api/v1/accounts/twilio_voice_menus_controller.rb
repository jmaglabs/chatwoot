# Configurações > Menus de atendimento: the menus by keys (URA) of the "Ligação (Twilio)" inboxes (administrators only).
# Each inbox picks its menu in its own settings (Channel::TwilioVoice#menu_settings).
class Api::V1::Accounts::TwilioVoiceMenusController < Api::V1::Accounts::BaseController
  before_action :check_admin_authorization?
  before_action :fetch_menu, only: [:show, :update, :destroy, :duplicate]

  rescue_from ActiveRecord::RecordInvalid, with: :render_menu_invalid

  def index
    @menus = menus.order(Arel.sql('LOWER(name)'))
    @inboxes = inboxes_by_menu
  end

  def show
    render_menu
  end

  def create
    @menu = menus.create!(menu_params)
    render_menu
  end

  def update
    @menu.update!(menu_params)
    render_menu
  end

  def duplicate
    @menu = @menu.duplicate!(I18n.t('twilio_voice_calls.menu.copy_suffix'))
    render_menu
  end

  def destroy
    @menu.destroy!
    head :ok
  end

  private

  def menus
    Current.account.twilio_voice_menus
  end

  def fetch_menu
    @menu = menus.find(params[:id])
  end

  def menu_params
    params.require(:twilio_voice_menu).permit(:name, :greeting, :timeout_seconds, :max_attempts,
                                              options: [:digit, :label, :action, :target_id, :message],
                                              fallback: [:action, :target_id, :message])
  end

  # { menu_id => [{ id:, name:, after_hours: }] } for the list and the warning before deleting.
  def inboxes_by_menu
    inboxes = Current.account.inboxes.where(channel_type: 'Channel::TwilioVoice').includes(:channel)
    inboxes.each_with_object(Hash.new { |hash, key| hash[key] = [] }) do |inbox, map|
      settings = inbox.channel.menu
      map[settings.menu_id] << { id: inbox.id, name: inbox.name, after_hours: false } if settings.menu_id
      map[settings.after_hours_menu_id] << { id: inbox.id, name: inbox.name, after_hours: true } if settings.after_hours_menu_id
    end
  end

  def render_menu
    @inboxes = inboxes_by_menu
    render :show
  end

  # Codes the screen translates: "name.taken", "options.repeated_digit", "fallback.invalid_team"...
  def render_menu_invalid(exception)
    errors = exception.record.errors
    render json: { message: errors.full_messages.join(', '),
                   codes: errors.map { |error| "#{error.attribute}.#{error.options[:message] || error.type}" }.uniq },
           status: :unprocessable_entity
  end
end
