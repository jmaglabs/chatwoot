# The actions that ask Google about one profile of the account. Administrators only.
module GoogleBusinessProfileCall
  extend ActiveSupport::Concern

  included do
    account_system :social
    before_action :check_admin_authorization?
    before_action :fetch_google_profile

    rescue_from GoogleBusiness::Error do |error|
      @google_profile.google_business_connection.refuse_token!(@used_token, error.message) if error.login?
      render json: { message: error.message, code: error.reason }, status: :unprocessable_entity
    end
  end

  private

  def fetch_google_profile
    @google_profile = GoogleBusinessProfile.where(account_id: Current.account.id).find(params[:google_business_profile_id])
    raise GoogleBusiness::Error, :token_required unless @google_profile.working?
  end

  def google
    @google ||= begin
      @used_token = @google_profile.google_business_connection.refresh_token
      GoogleBusiness::Client.new(@used_token)
    end
  end

  # On the clock of the account: Google does not say the one of the business.
  def today
    Time.current.in_time_zone(SocialPresenter.timezone(Current.account)).to_date
  end

  # Changes the profile on Google and tells it in the activity log: also when the answer was lost, since Google may have it.
  # fields: the names of what changes.
  def change_on_google(*fields, unconfirmed:)
    # First, so that no answer from here on means that nobody knows.
    google.sign_in
    begin
      answer = yield
    rescue GoogleBusiness::Error => e
      raise unless e.reason == :unreachable
    end
    @google_profile.tell_change(*fields, confirmed: e.nil?)
    raise GoogleBusiness::Error, unconfirmed if e

    answer
  end
end
