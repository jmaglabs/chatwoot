# == Schema Information
#
# Table name: crm_lead_source_events
#
#  id              :bigint           not null, primary key
#  error_code      :string(60)
#  error_fields    :string           default([]), not null, is an Array
#  payload_excerpt :jsonb            not null
#  remote_ip_hash  :string(64)
#  status          :integer          default("accepted"), not null
#  created_at      :datetime         not null
#  account_id      :bigint           not null
#  contact_id      :bigint
#  lead_source_id  :bigint           not null
#  task_id         :bigint
#
# Indexes
#
#  index_crm_lead_source_events_on_account_id                     (account_id)
#  index_crm_lead_source_events_on_created_at                     (created_at)
#  index_crm_lead_source_events_on_lead_source_id_and_created_at  (lead_source_id,created_at)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (contact_id => contacts.id) ON DELETE => nullify
#  fk_rails_...  (lead_source_id => crm_lead_sources.id) ON DELETE => cascade
#  fk_rails_...  (task_id => crm_tasks.id) ON DELETE => nullify
#
# One delivery received by a lead source ("Últimos recebimentos"). It keeps a
# trimmed copy of the payload and a keyed hash of the sender IP, never the IP.
class CrmLeadSourceEvent < ApplicationRecord
  RETENTION = 30.days
  RECENT_LIMIT = 50
  EXCERPT_MAX_BYTES = 8.kilobytes
  EXCERPT_MAX_STRING = 500
  EXCERPT_MAX_KEYS = 50
  EXCERPT_MAX_DEPTH = 4
  ERROR_CODES = %w[missing_contact_data missing_required_fields invalid_fields invalid_payload stage_missing
                   conversation_not_created].freeze

  belongs_to :account
  belongs_to :lead_source, class_name: 'CrmLeadSource', inverse_of: :events
  belongs_to :contact, optional: true
  belongs_to :task, class_name: 'CrmTask', optional: true

  enum :status, { accepted: 0, rejected: 1, test: 2 }, prefix: true

  validates :error_code, length: { maximum: 60 }

  scope :recent, -> { order(created_at: :desc, id: :desc).limit(RECENT_LIMIT) }

  def self.hash_ip(remote_ip)
    return if remote_ip.blank?

    OpenSSL::HMAC.hexdigest('SHA256', Rails.application.secret_key_base.to_s, remote_ip.to_s)
  end

  # Copy of the payload small enough to keep: sensitive keys filtered, long
  # strings cut, nesting and key counts capped, and at most ~8 KB of JSON.
  def self.excerpt(payload)
    filtered = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters).filter(payload.to_h)
    trimmed = trim(filtered, 0)
    return trimmed if trimmed.to_json.bytesize <= EXCERPT_MAX_BYTES

    shrink(trimmed)
  end

  def self.trim(value, depth)
    case value
    when Hash then trim_hash(value, depth)
    when Array
      value.first(EXCERPT_MAX_KEYS).map { |item| trim(item, depth + 1) }
    when String
      value.truncate(EXCERPT_MAX_STRING)
    else
      scalar?(value) ? value : value.to_s.truncate(EXCERPT_MAX_STRING)
    end
  end

  def self.trim_hash(hash, depth)
    return '…' if depth >= EXCERPT_MAX_DEPTH

    hash.first(EXCERPT_MAX_KEYS).to_h { |key, item| [key.to_s.truncate(100), trim(item, depth + 1)] }
  end

  def self.scalar?(value)
    value.is_a?(Numeric) || [true, false, nil].include?(value)
  end

  # Too big even after trimming: keep the top-level keys with short values.
  def self.shrink(payload)
    result = {}
    payload.each do |key, value|
      short = value.is_a?(String) ? value.truncate(80) : value.to_json.truncate(80)
      candidate = result.merge(key => short)
      break if candidate.to_json.bytesize > EXCERPT_MAX_BYTES - 64

      result = candidate
    end
    result.merge('…' => true)
  end

  private_class_method :trim, :trim_hash, :scalar?, :shrink
end
