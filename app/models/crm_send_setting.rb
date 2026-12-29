# == Schema Information
#
# Table name: crm_send_settings
#
#  id               :bigint           not null, primary key
#  opt_out_enabled  :boolean          default(TRUE), not null
#  opt_out_keywords :string           default(["SAIR", "PARAR", "STOP", "CANCELAR"]), not null, is an Array
#  pause_reason     :string(255)
#  paused           :boolean          default(FALSE), not null
#  paused_at        :datetime
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#  account_id       :bigint           not null
#  paused_by_id     :bigint
#
# Indexes
#
#  index_crm_send_settings_on_account_id  (account_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (paused_by_id => users.id) ON DELETE => nullify
#

# Account-wide "stop sending" settings for automated messages (Crm::Outbound):
# - exit keywords: a customer message that is exactly one of them marks the
#   contact as opted out (CrmContactOptOut). Detection never replies.
# - emergency pause: while paused, nothing automated goes out in the account.
# Accounts without a row use the column defaults (keywords on, not paused).
class CrmSendSetting < ApplicationRecord
  logs_activity ignore: %i[paused_at paused_by_id]

  DEFAULT_KEYWORDS = %w[SAIR PARAR STOP CANCELAR].freeze
  MAX_KEYWORDS = 30
  MAX_KEYWORD_LENGTH = 60
  MAX_REASON_LENGTH = 255

  belongs_to :account
  belongs_to :paused_by, class_name: 'User', optional: true

  before_validation :normalize_keywords
  before_validation :normalize_reason

  validates :account_id, uniqueness: true
  validates :pause_reason, length: { maximum: MAX_REASON_LENGTH, message: ->(*) { error_text(:reason_too_long) } }
  validate :keywords_valid

  class << self
    def error_text(key, **)
      I18n.t("crm_send_stop.errors.#{key}", **)
    end

    # The saved settings of an account, or unsaved defaults.
    def for(account)
      find_or_initialize_by(account_id: account_id_of(account))
    end

    # True while an administrator has paused every automated send of the account.
    def paused?(account)
      exists?(account_id: account_id_of(account), paused: true)
    end

    # The exit keyword `text` matches in this account, or nil (also nil when
    # keyword detection is off).
    def opt_out_keyword(account, text)
      settings = find_by(account_id: account_id_of(account))
      return Crm::SendStop::KeywordMatcher.match(text, DEFAULT_KEYWORDS) if settings.nil?
      return unless settings.opt_out_enabled?

      Crm::SendStop::KeywordMatcher.match(text, settings.opt_out_keywords)
    end

    private

    def account_id_of(account)
      account.is_a?(Account) ? account.id : account
    end
  end

  # Turns the pause on (keeps who/when of the first pause if already paused).
  def pause(user:, reason: nil)
    unless paused?
      self.paused = true
      self.paused_at = Time.current
      self.paused_by = user.is_a?(User) ? user : nil
    end
    self.pause_reason = reason unless reason.nil?
  end

  # Lifts the pause. Bubbles skipped while paused stay skipped; bubbles still
  # queued go out at their time.
  def resume
    self.paused = false
    self.paused_at = nil
    self.paused_by = nil
    self.pause_reason = nil
  end

  private

  # Upper case, single spaces, no blanks, no duplicates (by matching form).
  def normalize_keywords
    seen = Set.new
    self.opt_out_keywords = Array(opt_out_keywords).filter_map do |keyword|
      value = keyword.to_s.squish.upcase
      next if value.blank?

      key = Crm::SendStop::KeywordMatcher.normalize(value)
      next value if key.empty?
      next unless seen.add?(key)

      value
    end
  end

  def normalize_reason
    self.pause_reason = pause_reason.to_s.squish.presence
  end

  def keywords_valid
    keywords = Array(opt_out_keywords)
    errors.add(:opt_out_keywords, self.class.error_text(:too_many_keywords, count: MAX_KEYWORDS)) if keywords.size > MAX_KEYWORDS
    if keywords.any? { |keyword| keyword.length > MAX_KEYWORD_LENGTH }
      errors.add(:opt_out_keywords, self.class.error_text(:keyword_too_long, count: MAX_KEYWORD_LENGTH))
    end
    return unless keywords.any? { |keyword| Crm::SendStop::KeywordMatcher.normalize(keyword).empty? }

    errors.add(:opt_out_keywords, self.class.error_text(:keyword_invalid))
  end
end
