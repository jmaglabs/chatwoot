# == Schema Information
#
# Table name: crm_ai_voice_keys
#
#  id                 :bigint           not null, primary key
#  api_key            :text             not null
#  api_key_hint       :string(8)
#  api_key_updated_at :datetime
#  enabled            :boolean          default(TRUE), not null
#  provider           :string(20)       not null
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#  account_id         :bigint           not null
#
# The account's key of one voice service (Configurações da IA > Vozes), encrypted
# like the AI keys: ElevenLabs, Inworld, Deepgram or OpenRouter. Turned off, it stays saved and no agent speaks with it. Only the last
# characters ever come back.
#
# The OpenRouter key is also the AI provider key of OpenRouter (Crm::Ai::AccountProvider.key_for):
# chat, photos and audios. Turned off, none of it runs. Of OpenRouter, and only of it, an account
# can have several (CrmAiAccountKey).
class CrmAiVoiceKey < ApplicationRecord
  include CrmAiAccountKey

  MIN_API_KEY_LENGTH = 8
  MAX_API_KEY_LENGTH = 500
  HINT_LENGTH = 4
  AUDITED_ATTRIBUTES = %w[provider name api_key_hint api_key_updated_at enabled].freeze

  belongs_to :account

  encrypts :api_key

  audited associated_with: :account, only: AUDITED_ATTRIBUTES.map(&:to_sym), on: %i[create update destroy]

  validates :provider, inclusion: { in: Crm::Ai::Voice::KEY_PROVIDERS, message: ->(*) { CrmAiSetting.error_text(:voice_provider_invalid) } },
                       uniqueness: { scope: :account_id, unless: :openrouter?, message: ->(*) { CrmAiSetting.error_text(:voice_key_exists) } }
  validates :api_key, presence: { message: ->(*) { CrmAiSetting.error_text(:api_key_blank) } }
  validates :api_key, length: { in: MIN_API_KEY_LENGTH..MAX_API_KEY_LENGTH, message: ->(*) { CrmAiSetting.error_text(:web_search_api_key_invalid) } },
                      format: { without: /\s/, message: ->(*) { CrmAiSetting.error_text(:web_search_api_key_invalid) } }, allow_blank: true
  validate :api_key_needs_encryption

  before_validation :normalize
  before_validation :stamp_api_key

  scope :usable, -> { where(enabled: true) }

  # Same shape as CrmAiProviderKey: OpenRouter always goes to its own address.
  def api_base_url
    nil
  end

  private

  def openrouter?
    provider == Crm::Ai::AccountProvider::OPENROUTER
  end

  def normalize
    self.provider = provider.to_s.strip.downcase.presence
    self.api_key = api_key.to_s.strip.presence if api_key_changed?
  end

  def stamp_api_key
    return unless api_key_changed?

    self.api_key_hint = api_key&.last(HINT_LENGTH)
    self.api_key_updated_at = Time.current
  end

  def api_key_needs_encryption
    return if CrmAiSetting.encryption_available? || !api_key_changed? || api_key.blank?

    errors.add(:api_key, CrmAiSetting.error_text(:encryption_unavailable))
  end
end
