# Why the Google Business profiles could not be read or saved. `reason` is a key
# of google_business.errors, which has the text for the screen:
#   token_required, token_refused, permission_missing  the login of the account
#   project_not_approved, api_disabled, oauth_app_refused  the Google project
#   access_denied, limit, unreachable, too_slow  the answer of Google
#   profile_unknown, profile_taken  the profile somebody chose
class GoogleBusiness::Error < StandardError
  # Only connecting again fixes these.
  LOGIN = %i[token_refused permission_missing].freeze

  attr_reader :reason

  def initialize(reason, **values)
    @reason = reason
    super(I18n.t("google_business.errors.#{reason}", **values))
  end

  def login?
    LOGIN.include?(reason)
  end
end
