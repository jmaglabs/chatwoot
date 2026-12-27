# What the saved AI keys have in common (CrmAiProviderKey and the OpenRouter ones of CrmAiVoiceKey):
# an account can have several of the same provider, each with an optional name. The first one saved is
# the one used outside the list of Configurações da IA (Crm::Ai::AccountChain).
#
# last_error_code/last_error_at: the provider refused the key (Crm::Ai::Errors::REFUSED). For
# REST_TIME the calls that have a reserve skip it. Not audited: they say how the key is, not what
# somebody changed.
module CrmAiAccountKey
  extend ActiveSupport::Concern

  MAX_NAME = 60
  MAX_PER_PROVIDER = 10
  REST_TIME = 10.minutes

  included do
    validates :name, length: { maximum: MAX_NAME, message: ->(*) { CrmAiSetting.error_text(:key_name_long) } }
    validate :keys_within_limit, on: :create

    before_validation -> { self.name = name.to_s.squish.presence }
    before_save :forget_refusal, if: :api_key_changed?
    after_destroy :leave_chain
  end

  class_methods do
    # The first key of the provider, or nil.
    def for(account, provider)
      where(account_id: account.id, provider: provider).order(:id).first if provider.present?
    end
  end

  # The provider refused it a moment ago.
  def resting?
    last_error_at.present? && last_error_at > REST_TIME.ago
  end

  def refused!(code)
    update_columns(last_error_code: code, last_error_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
  end

  def works!
    update_columns(last_error_code: nil, last_error_at: nil) if last_error_at # rubocop:disable Rails/SkipsModelValidations
  end

  private

  def forget_refusal
    self.last_error_code = nil
    self.last_error_at = nil
  end

  def keys_within_limit
    return if self.class.where(account_id: account_id, provider: provider).count < MAX_PER_PROVIDER

    errors.add(:base, CrmAiSetting.error_text(:keys_too_many, count: MAX_PER_PROVIDER))
  end

  # The list of the account never points to a key that is gone.
  def leave_chain
    setting = CrmAiSetting.find_by(account_id: account_id)
    left = setting&.ai_chain.to_a.reject { |item| item['provider'] == provider && item['key_id'] == id }
    return if setting.nil? || left.size == setting.ai_chain.size

    setting.ai_chain = left
    setting.save!(validate: false)
  end
end
