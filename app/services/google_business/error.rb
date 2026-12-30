# Why the Google Business profiles or reviews could not be read or changed. `reason`
# is a key of google_business.errors, which has the text for the screen:
#   token_required, profiles_unchecked, token_refused, permission_missing  the login of the account
#   project_not_approved, api_disabled, oauth_app_refused  the Google project
#   access_denied, limit, unreachable, too_slow  the answer of Google
#   profile_unknown, profile_taken, busy  the profile somebody chose
#   reviews_denied, review_gone, review_refused  the reviews of a profile
#   posts_denied, post_gone, post_refused  the posts of a profile
#   profile_denied, profile_gone, profile_refused, profile_changed  the data and the numbers of a profile
#   photos_denied, photo_*  the photos of a profile
#   name_blank, phone_invalid, website_invalid, description_long, hours_*, special_*  what the person typed in the page "Perfil"
#   reply_*, review_changed, already_replied, no_reply  the answer to a review
class GoogleBusiness::Error < StandardError
  # Only connecting again fixes these.
  LOGIN = %i[token_refused permission_missing].freeze
  # About one profile or one answer: the next profile may work.
  ONE_PROFILE = %i[reviews_denied unreachable].freeze

  # detail: what Google said, in English; not for the screen.
  attr_reader :reason, :detail

  def initialize(reason, detail: nil, **values)
    @reason = reason
    @detail = detail
    super(I18n.t("google_business.errors.#{reason}", **values))
  end

  def login?
    LOGIN.include?(reason)
  end

  def one_profile?
    ONE_PROFILE.include?(reason)
  end
end
