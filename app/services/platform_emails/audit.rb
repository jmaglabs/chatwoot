# Records the emails the platform sends, for Super Admin > Monitor > Email audit. Writing the audit must never stop or
# change an email, so every error here is only logged, without the recipient.
module PlatformEmails::Audit
  RETRY_UPDATE = Arel.sql(<<~SQL.squish)
    attempts = platform_email_deliveries.attempts + 1,
    state = EXCLUDED.state,
    reason = EXCLUDED.reason,
    server_code = EXCLUDED.server_code,
    smtp_source = EXCLUDED.smtp_source,
    sender = EXCLUDED.sender,
    message_id = EXCLUDED.message_id,
    updated_at = EXCLUDED.updated_at
  SQL
  NO_SERVER = 'none'.freeze

  class << self
    # details: reason, account_id, sender, message_id and error. The error is only classified: its text may repeat the
    # credentials or a link, so it is not saved.
    def record(kind:, state:, recipients:, source:, **details)
      safely do
        recipients = Array(recipients).compact_blank.join(', ')
        state = :skipped if state == :failed && source.to_s == NO_SERVER && details[:reason].nil?
        save(
          delivery_key: delivery_key(kind, recipients), kind: kind, state: PlatformEmailDelivery.states.fetch(state.to_s),
          recipients: recipients, smtp_source: source.to_s, attempts: 1, created_at: Time.current, updated_at: Time.current,
          **failure(state, recipients, details), **details.slice(:account_id, :sender, :message_id)
        )
      end
    end

    def safely
      yield
    rescue StandardError => e
      Rails.logger.warn("Platform email audit could not write (#{e.class.name})")
      nil
    end

    private

    # Sidekiq runs the same job again when it fails: the job id keeps all the attempts in one row.
    def delivery_key(kind, recipients)
      job_id = ActiveSupport::ExecutionContext.to_h[:job]&.job_id
      job_id ? Digest::SHA256.hexdigest([job_id, kind, recipients].join("\n")) : SecureRandom.uuid
    end

    def failure(state, recipients, details)
      reason = details[:reason] || reason_for(details[:error], recipients) if state == :failed
      { reason: reason, server_code: SmtpFailure.server_code(details[:error]) }
    end

    def reason_for(error, recipients)
      return 'no_recipient' if recipients.blank?
      return 'try_later' if error.is_a?(Net::SMTPServerBusy)
      return 'recipient_refused' if SmtpFailure.server_code(error).to_s.match?(/ 5\.1\.(1|2|3|6|10)\z/)

      SmtpFailure.reason(error).to_s
    end

    # Some jobs send the email inside a transaction, which rolls back when the email fails. The record is then written
    # when the transaction ends, whatever its end, so it is not lost and an error in it does not break the transaction.
    def save(values)
      transaction = ActiveRecord::Base.current_transaction
      return write(values) unless transaction.open?

      transaction.after_commit { safely { write(values) } }
      transaction.after_rollback { safely { save(values) } }
    end

    def write(values)
      PlatformEmailDelivery.upsert( # rubocop:disable Rails/SkipsModelValidations
        values, unique_by: :delivery_key, on_duplicate: RETRY_UPDATE, record_timestamps: false
      )
    end
  end
end
