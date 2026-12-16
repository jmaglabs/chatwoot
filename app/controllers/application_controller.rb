class ApplicationController < ActionController::Base
  include DeviseTokenAuth::Concerns::SetUserByToken
  include RequestExceptionHandler
  include Pundit::Authorization
  include SwitchLocale
  include TrackSessionActivity

  skip_before_action :verify_authenticity_token

  before_action :set_current_user, unless: :devise_controller?
  around_action :switch_locale
  around_action :handle_with_exception, unless: :devise_controller?

  private

  def set_current_user
    @user ||= current_user
    Current.user = @user
  end

  # Usado pelo gem audited (config/initializers/audited.rb) para gravar o autor
  # de cada alteração. Só usuários do painel entram como autor; bots e sistema
  # ficam sem autor.
  def audit_actor
    actor = Current.user if respond_to?(:authenticate_by_access_token?, true) && authenticate_by_access_token?
    actor ||= current_user
    actor.is_a?(User) ? actor : nil
  end

  def pundit_user
    {
      user: Current.user,
      account: Current.account,
      account_user: Current.account_user
    }
  end
end
