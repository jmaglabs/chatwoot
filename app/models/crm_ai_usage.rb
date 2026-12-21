# == Schema Information
#
# Table name: crm_ai_usages
#
#  id                :bigint           not null, primary key
#  cost_cents        :decimal(14, 6)   default(0.0), not null
#  cost_currency     :string(3)        default("USD"), not null
#  error_code        :string(60)
#  feature           :string(40)       not null
#  input_tokens      :integer          default(0), not null
#  latency_ms        :integer
#  model             :string(120)
#  output_tokens     :integer          default(0), not null
#  provider          :string(20)
#  source_type       :string(60)
#  status            :string(20)       not null
#  created_at        :datetime         not null
#  account_id        :bigint           not null
#  background_run_id :bigint
#  conversation_id   :bigint
#  source_id         :bigint
#
# Indexes
#
#  index_crm_ai_usages_on_account_id_and_created_at              (account_id,created_at)
#  index_crm_ai_usages_on_account_id_and_feature_and_created_at  (account_id,feature,created_at)
#  index_crm_ai_usages_on_background_run_id                      (background_run_id) WHERE (background_run_id IS NOT NULL)
#  index_crm_ai_usages_on_source_type_and_source_id              (source_type,source_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#
# One row per CRM AI call attempt: tokens, estimated cost (US dollar
# cents, 6 decimals) and outcome. Prompt and response text are never stored.
class CrmAiUsage < ApplicationRecord
  # pending = budget reserved for a call still running (see Crm::Ai::Client).
  STATUSES = %w[pending ok error blocked_budget blocked_disabled blocked_provider].freeze
  BLOCKED_STATUSES = %w[blocked_budget blocked_disabled blocked_provider].freeze
  # Features known today; later PRs may add more (same format).
  FEATURES = %w[agent router reply_suggestion classify_reply self_learning instruction_coach faq_answer conversation_classifier test
                audio_transcription setup_assistant web_search daily_audit voice_call voice_call_test voice_reply voice_sample].freeze
  FEATURE_FORMAT = /\A[a-z][a-z0-9_]{0,39}\z/

  # 'BRL' only on a row saved by an image from before the dollar (see Crm::Ai::DollarConversion).
  attribute :cost_currency, :string, default: Crm::Ai::Pricing::CURRENCY

  belongs_to :account
  # No foreign key: usage history outlives deleted conversations.
  belongs_to :conversation, optional: true
  # Set while a background run (CrmAiBackgroundRun.track) makes the call.
  belongs_to :background_run, class_name: 'CrmAiBackgroundRun', optional: true

  validates :feature, format: { with: FEATURE_FORMAT }
  validates :status, inclusion: { in: STATUSES }
  validates :input_tokens, :output_tokens, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :cost_cents, numericality: { greater_than_or_equal_to: 0 }

  scope :recent_first, -> { order(created_at: :desc, id: :desc) }
  scope :created_between, ->(range) { where(created_at: range) }
end
