# Where Google sends the administrator back after Configurações > Google Ads >
# Conectar (Crm::AdSpend::GoogleLogin). Saves the login; nothing is read until
# an ad account is chosen. Codes and tokens never go to the log.
class GoogleAds::CallbacksController < ApplicationController
  def show
    @state = login.read_state(params[:state])
    return redirect_to('/') if @state.nil? || !same_browser?

    redirect_to "/app/accounts/#{@state[:account_id]}/settings/google-ads?result=#{result}"
  end

  private

  def result
    return 'not_allowed' unless allowed?
    return 'denied' if params[:code].blank?

    save(login.refresh_token(params[:code]))
    'connected'
  rescue Crm::AdSpend::GoogleLogin::Incomplete
    'incomplete'
  rescue OAuth2::Error, Faraday::Error => e
    Rails.logger.warn("[GoogleAds] login failed for account #{account.id} (#{e.class.name})")
    'failed'
  end

  def save(refresh_token)
    CrmGoogleConnection.for(account).connect!(refresh_token, user)
    Crm::AdSpend::SyncAllJob.enqueue_for(account.id, platform: 'google')
  end

  def login
    @login ||= Crm::AdSpend::GoogleLogin.new
  end

  def same_browser?
    nonce = cookies.encrypted[Crm::AdSpend::GoogleLogin::COOKIE].to_s
    cookies.delete(Crm::AdSpend::GoogleLogin::COOKIE)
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
    account&.active? && AccountModules.enabled?(account, 'crm_ads') &&
      account.account_users.administrator.exists?(user_id: user&.id)
  end
end
