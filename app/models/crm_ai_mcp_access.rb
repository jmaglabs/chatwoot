# An access an administrator gives to an external AI (Claude Code, Codex, OpenBot...) to read and
# improve the AI agents of the account through the MCP server (POST /mcp, Mcp::AiAgents::Profile).
#
# It is not an AccessToken: it opens nothing but those MCP tools, never conversations or contacts,
# and a bot token never opens them. The key is shown once, when it is created; only its SHA-256
# digest and last characters are kept (it has 256 random bits, so a plain digest is enough).
#
# It acts with the authority of who created it: it stops when that person is no longer an
# administrator of the account. Revoking keeps the row, so drafts and the history still say who wrote.
# == Schema Information
#
# Table name: crm_ai_mcp_accesses
#
#  id                 :bigint           not null, primary key
#  can_publish        :boolean          default(FALSE), not null
#  can_save_drafts    :boolean          default(TRUE), not null
#  can_test           :boolean          default(FALSE), not null
#  can_write_articles :boolean          default(TRUE), not null
#  last_used_at       :datetime
#  name               :string(60)       not null
#  revoked_at         :datetime
#  token_digest       :string(64)       not null
#  token_hint         :string(4)        not null
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#  account_id         :bigint           not null
#  created_by_id      :bigint
#
# Indexes
#
#  index_crm_ai_mcp_accesses_on_account_id     (account_id)
#  index_crm_ai_mcp_accesses_on_created_by_id  (created_by_id)
#  index_crm_ai_mcp_accesses_on_token_digest   (token_digest) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (created_by_id => users.id) ON DELETE => nullify
#
class CrmAiMcpAccess < ApplicationRecord
  # Tells this key from a bot token before any lookup.
  TOKEN_PREFIX = 'cwai_'.freeze
  HINT_LENGTH = 4
  MAX_NAME = 60
  MAX_PER_ACCOUNT = 10
  PERMISSIONS = %w[can_save_drafts can_write_articles can_test can_publish].freeze
  LAST_USED_PRECISION = 1.minute

  belongs_to :account
  belongs_to :created_by, class_name: 'User', optional: true

  # Only on the record that was just created.
  attr_reader :token

  # The digest is never audited.
  audited associated_with: :account, only: [:name, :revoked_at, *PERMISSIONS.map(&:to_sym)], on: %i[create update]

  before_validation { self.name = name.to_s.squish }
  before_validation :generate_token, on: :create

  validates :name, presence: { message: ->(*) { error_text(:name_blank) } },
                   length: { maximum: MAX_NAME, message: ->(*) { error_text(:name_long) } }
  validates :created_by, presence: true, on: :create
  validates(*PERMISSIONS, inclusion: { in: [true, false] })
  validate :account_limit, on: :create

  scope :not_revoked, -> { where(revoked_at: nil) }

  class << self
    def token?(value)
      value.to_s.start_with?(TOKEN_PREFIX)
    end

    # The access of this key, or nil when it does not work (any more).
    def authenticate(value)
      return unless token?(value)

      access = not_revoked.find_by(token_digest: digest(value))
      access if access&.usable?
    end

    def digest(value)
      Digest::SHA256.hexdigest(value.to_s)
    end

    def error_text(key)
      I18n.t("crm_ai_mcp_accesses.errors.#{key}", max: MAX_PER_ACCOUNT)
    end
  end

  def usable?
    revoked_at.nil? && account.active? && creator_is_administrator?
  end

  def creator_is_administrator?
    created_by_id.present? && AccountUser.exists?(account_id: account_id, user_id: created_by_id, role: :administrator)
  end

  def revoke!
    update!(revoked_at: Time.current) if revoked_at.nil?
  end

  def mark_used!
    return if last_used_at && last_used_at > LAST_USED_PRECISION.ago

    update_columns(last_used_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
  end

  private

  def generate_token
    @token = "#{TOKEN_PREFIX}#{SecureRandom.urlsafe_base64(32)}"
    self.token_digest = self.class.digest(@token)
    self.token_hint = @token.last(HINT_LENGTH)
  end

  def account_limit
    return if account.nil? || self.class.not_revoked.where(account_id: account_id).count < MAX_PER_ACCOUNT

    errors.add(:base, self.class.error_text(:too_many))
  end
end
