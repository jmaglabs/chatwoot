# SMTP server saved in Super Admin > Settings > System email. While it exists, every system email goes through it and
# the SMTP_* environment variables are not used at all: the two sets are never mixed, so the password of one never
# reaches the server of the other. It is read from the database on each email, so a change needs no restart.
class InstallationSmtpSettings
  include ActiveModel::Model
  include ActiveModel::Attributes

  class UnreadablePasswordError < StandardError; end

  CONFIG_NAME = 'SMTP_SETTINGS'.freeze
  DEFAULT_SENDER = 'Chatwoot <accounts@chatwoot.com>'.freeze
  SECURITY_OPTIONS = %w[starttls ssl none].freeze
  NO_AUTHENTICATION = 'none'.freeze
  AUTHENTICATION_OPTIONS = ['plain', 'login', 'cram_md5', NO_AUTHENTICATION].freeze
  # Underscores are valid in container names, which a self-hosted relay may use.
  HOST_FORMAT = /\A[a-z0-9]([a-z0-9._-]*[a-z0-9])?\z/i
  OPEN_TIMEOUT = 15
  READ_TIMEOUT = 30

  attribute :address, :string
  attribute :port, :integer
  attribute :security, :string
  attribute :authentication, :string
  attribute :username, :string
  attribute :domain, :string
  attribute :sender, :string
  attribute :verify_certificate, :boolean, default: true

  STORED_ATTRIBUTES = %w[address port security authentication username domain sender verify_certificate].freeze

  attr_writer :password
  attr_accessor :encrypted_password, :password_problem

  validates :address, presence: { message: ->(*) { error_text(:address_required) } }
  validates :address, format: { with: HOST_FORMAT, message: ->(*) { error_text(:address_invalid) } }, allow_blank: true
  validates :port, inclusion: { in: 1..65_535, message: ->(*) { error_text(:port_invalid) } }
  validates :security, inclusion: { in: SECURITY_OPTIONS, message: ->(*) { error_text(:security_required) } }
  validates :authentication, inclusion: { in: AUTHENTICATION_OPTIONS, message: ->(*) { error_text(:authentication_required) } }
  validates :username, presence: { message: ->(*) { error_text(:username_required) } }, if: :login?
  validates :domain, format: { with: HOST_FORMAT, message: ->(*) { error_text(:domain_invalid) } }, allow_blank: true
  validate :password_available, if: :login?
  validate :sender_is_one_address

  class << self
    def current
      config = InstallationConfig.find_by(name: CONFIG_NAME)
      stored = config&.value
      return if stored.blank?

      new(stored.slice(*STORED_ATTRIBUTES)).tap { |settings| settings.encrypted_password = stored['encrypted_password'] }
    end

    # A blank password keeps the saved one, but only for the same server: otherwise whoever edits the address
    # could have the saved password sent somewhere else.
    def from_form(params)
      new(params.to_h.stringify_keys.slice(*STORED_ATTRIBUTES, 'password')).tap do |settings|
        settings.clean_values
        settings.reuse_password_of(current) if settings.login? && !settings.password?
      end
    end

    def clear!
      InstallationConfig.find_by(name: CONFIG_NAME)&.destroy!
    end

    def source
      current ? :super_admin : stack_source
    end

    def stack_source
      stack_configured? ? :stack : :none
    end

    def configured?
      source != :none
    end

    def stack_configured?
      ENV.fetch('SMTP_ADDRESS', nil).present?
    end

    # Sender chosen in Super Admin, else the one from the environment, else nil.
    def configured_sender
      current&.sender.presence || stack_sender
    end

    def stack_sender
      ENV.fetch('MAILER_SENDER_EMAIL', nil).presence
    end

    def sender
      configured_sender || DEFAULT_SENDER
    end

    # Kept here so specs can stub it without stubbing Chatwoot.encryption_configured?,
    # which other models read once, when they are first loaded.
    def encryption_available?
      Chatwoot.encryption_configured?
    end

    def error_text(key)
      I18n.t("super_admin.smtp.errors.#{key}")
    end
  end

  def save
    return false unless valid? && password_storable?

    config = InstallationConfig.find_or_initialize_by(name: CONFIG_NAME)
    # Locked: the generic installation config editor must not list it.
    config.locked = true
    config.value = attributes.slice(*STORED_ATTRIBUTES).merge('encrypted_password' => encrypt(password)).compact
    config.save!
  end

  def login?
    authentication.present? && authentication != NO_AUTHENTICATION
  end

  def password
    @password.presence || (decrypt(encrypted_password) if encrypted_password.present?)
  end

  def password?
    @password.present? || encrypted_password.present?
  end

  def password_unreadable?
    password
    false
  rescue UnreadablePasswordError
    true
  end

  # Options for Mail::SMTP. STARTTLS is always required when chosen, so the connection never falls back to plain text.
  def delivery_settings
    {
      address: address, port: port, domain: helo_domain,
      user_name: (username if login?), password: (password if login?), authentication: (authentication.to_sym if login?),
      tls: security == 'ssl', enable_starttls: security == 'starttls', enable_starttls_auto: false,
      openssl_verify_mode: verify_certificate ? 'peer' : 'none',
      open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT
    }
  end

  def effective_sender
    sender.presence || self.class.stack_sender || DEFAULT_SENDER
  end

  def clean_values
    assign_attributes(%w[address username domain sender].index_with { |name| public_send(name).to_s.strip.presence })
    self.username = @password = nil if authentication == NO_AUTHENTICATION
  end

  def reuse_password_of(saved)
    return unless saved&.password?
    return self.password_problem = :password_other_server unless saved.address.casecmp?(address.to_s)
    return self.password_problem = :password_unreadable if saved.password_unreadable?

    self.encrypted_password = saved.encrypted_password
  end

  # The password must not show up in logs or error reports.
  def inspect
    "#<#{self.class.name} #{address}:#{port}>"
  end

  private

  def helo_domain
    domain.presence || Mail::Address.new(effective_sender).domain.presence || 'localhost.localdomain'
  end

  def password_available
    errors.add(:password, self.class.error_text(password_problem || :password_required)) unless password?
  end

  def password_storable?
    return true if !login? || self.class.encryption_available?

    errors.add(:password, self.class.error_text(:encryption_missing))
    false
  end

  def sender_is_one_address
    if sender.present?
      errors.add(:sender, self.class.error_text(:sender_invalid)) unless one_address?(sender)
    elsif self.class.stack_sender.blank?
      errors.add(:sender, self.class.error_text(:sender_required))
    end
  end

  def one_address?(text)
    return false if text.match?(/[[:cntrl:]]/)

    addresses = Mail::AddressList.new(text).addresses.map { |item| item.address.to_s }
    addresses.one? && addresses.first.match?(URI::MailTo::EMAIL_REGEXP)
  rescue Mail::Field::ParseError
    false
  end

  def encrypt(value)
    ActiveRecord::Encryption.encryptor.encrypt(value) if login?
  end

  def decrypt(value)
    ActiveRecord::Encryption.encryptor.decrypt(value)
  rescue ActiveRecord::Encryption::Errors::Base
    raise UnreadablePasswordError, 'The SMTP password saved in Super Admin cannot be read. Type it again.', cause: nil
  end
end
