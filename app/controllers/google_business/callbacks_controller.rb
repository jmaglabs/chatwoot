# Where Google sends the administrator back after Conexões > Google Business >
# Conectar (GoogleBusiness::Login). Saves the login; the profiles are chosen next.
# Codes and tokens never go to the log.
class GoogleBusiness::CallbacksController < ApplicationController
  def show
    @state = login.read_state(params[:state])
    return redirect_to('/') if @state.nil? || !same_browser?

    redirect_to "/app/accounts/#{@state[:account_id]}/settings/google-business?result=#{result}"
  end

  private

  def result
    return 'not_allowed' unless allowed?
    return 'denied' if params[:code].blank?

    GoogleBusinessConnection.for(account).connect!(login.refresh_token(params[:code]), user)
    'connected'
  rescue GoogleBusiness::Login::PermissionMissing
    'permission_missing'
  rescue GoogleBusiness::Login::Incomplete
    'incomplete'
  rescue OAuth2::Error, Faraday::Error => e
    Rails.logger.warn("[GoogleBusiness] login failed for account #{account.id} (#{e.class.name})")
    'failed'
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
