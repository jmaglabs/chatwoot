# A Google login of an account for Google Business Profile (Google Meu Negócio). An account
# may have several, one for each Google account it uses, and each profile stays with one of
# them. The login goes away with its last profile (GoogleBusinessProfile#leave!).
#
# google_account_name ('accounts/1') and google_account_title tell which Google account it is.
# Empty until Google says it (GoogleBusiness::ProfileSelection#identify).
#
# The refresh token is encrypted and never leaves the server; the short-lived
# access tokens made from it are not saved.
class GoogleBusinessConnection < ApplicationRecord
  logs_activity only: %i[connected_at]

  TOKEN_STATUSES = %w[missing ok invalid].freeze

  encrypts :refresh_token if Chatwoot.encryption_configured?
  self.filter_attributes += [:refresh_token]

  belongs_to :account
  belongs_to :connected_by, class_name: 'User', optional: true
  has_many :profiles, class_name: 'GoogleBusinessProfile', dependent: :delete_all

  validates :token_status, inclusion: { in: TOKEN_STATUSES }

  # Saves a login that just came from Google. The same Google account again renews its login;
  # another one never touches the logins that are there. owner: GoogleBusiness::Client#owner.
  def self.connect!(account, refresh_token, user, owner)
    # Two administrators may finish at the same time.
    account.with_lock('FOR NO KEY UPDATE') do
      same = where(account_id: account.id).order(:id).find_by(owner.slice(:google_account_name)) if owner.present?
      (same || new(account: account)).tap { |connection| connection.renew!(refresh_token, user, owner) }
    end
  end

  # 'Conectar de novo' of this login. nil when it worked. Otherwise nothing changes, and the
  # answer is why (a result of the page). reached: the location names the new login reaches,
  # only needed while this login does not know its Google account.
  def reconnect!(refresh_token, user, owner, reached: nil)
    with_lock do
      refusal = refusal_of(owner, reached)
      renew!(refresh_token, user, owner) if refusal.nil?
      refusal
    end
  end

  # The profiles stay: reconnecting is how an expired login is fixed. When this login did not
  # know its Google account, they are not used until they are checked with it
  # (GoogleBusiness::ProfileSelection#check).
  def renew!(refresh_token, user, owner)
    same = owner.present? && owner[:google_account_name] == google_account_name
    update!(refresh_token: refresh_token, connected_by: user, connected_at: Time.current,
            google_account_name: owner[:google_account_name], google_account_title: owner[:google_account_title],
            profiles_checked_at: (profiles_checked_at if same), token_status: 'ok', token_error: nil, token_checked_at: Time.current)
  end

  # A login that nobody uses. Only forgets the token here. Asking Google to revoke it would
  # also cut the Gmail inboxes and the Google Ads that the same person connected with the
  # same Google app. false when it still has a profile.
  def leave!
    with_lock do
      next false if profiles.exists?

      destroy!
      true
    end
  end

  def token_configured?
    refresh_token.present?
  end

  # Chosen profiles that nobody knows yet if the current login reaches.
  def profiles_to_check?
    token_configured? && profiles_checked_at.nil? && profiles.exists?
  end

  # Whether the reviews of the profiles can be read and answered now.
  def ready?
    token_status == 'ok' && token_configured? && !profiles_to_check?
  end

  # Google refused `used_token`. Nothing to record when somebody connected again
  # or removed it while Google was answering.
  def refuse_token!(used_token, message)
    with_lock do
      next if refresh_token != used_token

      update!(token_status: 'invalid', token_error: message.to_s.truncate(255), token_checked_at: Time.current)
    end
  rescue ActiveRecord::RecordNotFound
    nil
  end

  def serializable_hash(options = nil)
    super.except('refresh_token')
  end

  private

  # Never takes a login without knowing that it is the same Google account: by its name or,
  # for the ones from before the name was saved, by the profiles.
  def refusal_of(owner, reached)
    return 'unconfirmed' if owner.blank?
    return ('other_account' if google_account_name != owner[:google_account_name]) if google_account_name
    return 'unconfirmed' if reached.nil?

    needed = profiles.reachable.pluck(:location_name).presence || profiles.pluck(:location_name)
    'profiles_missing' if (needed - reached).any?
  end
end
