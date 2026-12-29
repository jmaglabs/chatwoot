# Where Google sends the administrator back after entering with a Google account in
# Conexões > Google Business (GoogleBusiness::Login). Saves the login; the profiles are
# chosen next. Codes and tokens never go to the log.
class GoogleBusiness::CallbacksController < ApplicationController
  def show
    @state = login.read_state(params[:state])
    return redirect_to('/') if @state.nil? || !same_browser?

    answer = { result: result, login: @connection&.id }.compact
    redirect_to "/app/accounts/#{@state[:account_id]}/settings/google-business#{profile_path}?#{answer.to_query}"
  end

  private

  # The page the person came from, when it was the one of a profile.
  def profile_path
    "/#{@state[:profile_id]}" if @state[:profile_id]
  end

  def result
    return 'not_allowed' unless allowed?
    return 'denied' if params[:code].blank?

    save(login.refresh_token(params[:code]))
  rescue GoogleBusiness::Login::PermissionMissing
    'permission_missing'
  rescue GoogleBusiness::Login::Incomplete
    'incomplete'
  rescue OAuth2::Error, Faraday::Error => e
    Rails.logger.warn("[GoogleBusiness] login failed for account #{account.id} (#{e.class.name})")
    'failed'
  end

  def save(token)
    client = GoogleBusiness::Client.new(token)
    owner = owner_of(client)
    @connection = GoogleBusinessConnection.find_by(id: @state[:connection_id], account_id: account.id) if @state[:connection_id]
    if @connection
      refusal = @connection.reconnect!(token, user, owner, reached: reached_by(client, owner))
      return refusal if refusal
    else
      @connection = GoogleBusinessConnection.connect!(account, token, user, owner)
    end
    check_profiles(client)
    'connected'
  end

  def owner_of(client)
    client.owner
  rescue GoogleBusiness::Error => e
    Rails.logger.warn("[GoogleBusiness] Google did not say who entered in account #{account.id} (#{e.reason})")
    {}
  end

  # The profiles the login that came back reaches, for a login that does not know its Google
  # account. nil when Google does not list them.
  def reached_by(client, owner)
    return if owner.blank? || @connection.google_account_name

    GoogleBusiness::ProfileSelection.new(@connection, client: client).reached
  rescue GoogleBusiness::Error => e
    Rails.logger.warn("[GoogleBusiness] login not confirmed for account #{account.id} (#{e.reason})")
    nil
  end

  # What the login reaches may be different now. Without an answer of Google, the page
  # says that the profiles are not checked and the job below tries again.
  def check_profiles(client)
    return unless @connection.profiles.exists?

    GoogleBusiness::ProfileSelection.new(@connection, client: client).check
  rescue GoogleBusiness::Error => e
    Rails.logger.warn("[GoogleBusiness] profiles not checked for account #{account.id} (#{e.reason})")
  ensure
    GoogleBusiness::SyncReviewsJob.perform_later(@connection.id)
  end

  def login
    @login ||= GoogleBusiness::Login.new
  end

  def same_browser?
    nonce = cookies.encrypted[GoogleBusiness::Login::COOKIE].to_s
    cookies.delete(GoogleBusiness::Login::COOKIE)
    nonce.present? && ActiveSupport::SecurityUtils.secure_compare(nonce, @state[:nonce].to_s)
  end

  def account
    @account ||= Account.find_by(id: @state[:account_id])
  end

  def user
    @user ||= User.find_by(id: @state[:user_id])
  end

  # Checked again: up to 15 minutes passed on the Google pages.
  def allowed?
    account&.active? && account.account_users.administrator.exists?(user_id: user&.id)
  end
end
