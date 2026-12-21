# Runs one LgpdAnonymization row: marks it running, anonymizes the contact,
# saves the counts and writes the audit log. Used by the manual job and by the
# automatic retention. Returns true when the contact was anonymized.
class Lgpd::AnonymizationRunner
  def initialize(anonymization, ip: nil)
    @anonymization = anonymization
    @ip = ip
  end

  def perform
    return false unless claim

    contact = Contact.find_by(account_id: @anonymization.account_id, id: @anonymization.contact_id)
    unless contact
      finish(status: 'failed', error_code: 'contact_missing')
      return false
    end

    counts = Lgpd::ContactAnonymizer.new(contact).perform
    finish(status: 'done', counts: counts, error_code: nil)
    AuditLogs::Recorder.contact_anonymized(@anonymization, @ip)
    true
  rescue StandardError => e
    finish(status: 'failed', error_code: 'internal')
    Rails.logger.error("[Lgpd] anonymization #{@anonymization.id} failed: #{e.class}")
    raise
  end

  private

  def claim
    @anonymization.with_lock do
      next false unless @anonymization.status == 'pending' || @anonymization.restartable?

      @anonymization.update!(status: 'running', started_at: Time.current, error_code: nil)
    end
  end

  def finish(**attributes)
    @anonymization.update!(**attributes, finished_at: Time.current)
  end
end
