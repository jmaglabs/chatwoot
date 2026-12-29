# Google login of one account for Google Business Profile (Google Meu Negócio).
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

  validates :account_id, uniqueness: true
  validates :token_status, inclusion: { in: TOKEN_STATUSES }

  # The saved connection of an account, or an unsaved empty one.
  def self.for(account)
    find_or_initialize_by(account_id: account.id)
  end

  # Two administrators may finish the first login at the same time: the last one stays.
  def self.connect!(account, refresh_token, user)
    self.for(account).tap { |connection| connection.connect!(refresh_token, user) }
  rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
    find_by!(account_id: account.id).tap { |connection| connection.connect!(refresh_token, user) }
  end

  # The chosen profiles stay: reconnecting is how an expired login is fixed. But
  # it may be another Google account, so they are not used until they are checked
  # with it (GoogleBusiness::ProfileSelection#check).
  def connect!(refresh_token, user)
    update!(refresh_token: refresh_token, connected_by: user, connected_at: Time.current, profiles_checked_at: nil,
            token_status: 'ok', token_error: nil, token_checked_at: Time.current)
  end

  # Only forgets the token here. Asking Google to revoke it would also cut the
  # Gmail inboxes and the Google Ads that the same person connected with the same
  # Google app. The profiles go too, so that another account can use them.
  def disconnect!
    with_lock do
      profiles.delete_all
      update!(refresh_token: nil, connected_by: nil, connected_at: nil, token_status: 'missing', token_error: nil, token_checked_at: nil,
              profiles_checked_at: nil)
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
  # or disconnected while Google was answering.
  def refuse_token!(used_token, message)
    with_lock do
      next if refresh_token != used_token

      update!(token_status: 'invalid', token_error: message.to_s.truncate(255), token_checked_at: Time.current)
    end
  end

  def serializable_hash(options = nil)
    super.except('refresh_token')
  end
end
