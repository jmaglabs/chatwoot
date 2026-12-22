# Configurações > Menus de atendimento: the menus by keys (URA) of the "Ligação (Twilio)" inboxes (administrators only).
# Each inbox picks its menu in its own settings (Channel::TwilioVoice#menu_settings).
class Api::V1::Accounts::TwilioVoiceMenusController < Api::V1::Accounts::BaseController
  before_action :check_admin_authorization?
  before_action :fetch_menu, only: [:show, :update, :destroy, :duplicate, :attach_greeting_audio, :remove_greeting_audio]

  rescue_from ActiveRecord::RecordInvalid, with: :render_menu_invalid

  def index
    @menus = menus.with_attached_greeting_audio.order(Arel.sql('LOWER(name)'))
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

  # Own recording of the greeting (multipart "audio"): mp3 or wav up to 5 MB, played instead of the text.
  def attach_greeting_audio
    file = params[:audio]
    code = greeting_audio_problem(file)
    return render(json: { codes: ["greeting_audio.#{code}"] }, status: :unprocessable_entity) if code

    @menu.greeting_audio.attach(file)
    render_menu
  end

  def remove_greeting_audio
    @menu.greeting_audio.purge_later if @menu.greeting_audio.attached?
    @menu.reload
    render_menu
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
                                              options: [:digit, :label, :action, :target_id, :message, :number],
                                              fallback: [:action, :target_id, :message, :number])
  end

  def greeting_audio_problem(file)
    return 'blank_audio' unless file.respond_to?(:content_type) && file.respond_to?(:size)
    return 'invalid_audio_type' unless TwilioVoiceMenu::AUDIO_TYPES.include?(file.content_type.to_s)

    'audio_too_large' if file.size > TwilioVoiceMenu::MAX_AUDIO_BYTES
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
