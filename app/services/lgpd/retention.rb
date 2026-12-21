# Automatic retention (LGPD): anonymizes the contacts with no activity for
# `months` months. Off by default; each account turns it on in
# Configurações > Privacidade (LGPD). Runs once a day (Lgpd::RetentionJob) and
# shows in Uso da IA > Em segundo plano as kind 'lgpd_retention'.
#
# A contact is left alone when it has a conversation that is not resolved or
# that moved after the cut-off date, or when it was already anonymized.
class Lgpd::Retention
  DEFAULT_MONTHS = 24
  MIN_MONTHS = 6
  MAX_MONTHS = 120
  # Per account and per day; the rest is done on the next days.
  DAILY_LIMIT = 500
  KIND = 'lgpd_retention'.freeze

  def self.settings(account)
    { enabled: ActiveModel::Type::Boolean.new.cast(account.lgpd_retention_enabled) || false,
      months: valid_months(account.lgpd_retention_months) || DEFAULT_MONTHS }
  end

  def self.valid_months(value)
    months = Integer(value, exception: false)
    months if months&.between?(MIN_MONTHS, MAX_MONTHS)
  end

  def initialize(account, months: nil)
    @account = account
    @months = self.class.valid_months(months) || self.class.settings(account)[:months]
  end

  def cutoff
    @cutoff ||= @months.months.ago
  end

  def eligible
    conversations = Conversation.where(account_id: @account.id)
    Contact.where(account_id: @account.id)
           .where('COALESCE(contacts.last_activity_at, contacts.created_at) < ?', cutoff)
           .where.not(id: LgpdAnonymization.where(account_id: @account.id).where.not(status: 'failed').select(:contact_id))
           .where.not(id: conversations.where.not(status: :resolved).select(:contact_id))
           .where.not(id: conversations.where('conversations.last_activity_at >= ?', cutoff).select(:contact_id))
  end

  def count
    eligible.count
  end

  # Only when the account has it on; the caller checks.
  def run!
    CrmAiBackgroundRun.track(account: @account, kind: KIND) do |run|
      eligible.order(:id).limit(DAILY_LIMIT).pluck(:id).each { |contact_id| anonymize(contact_id, run) }
    end
  end

  private

  def anonymize(contact_id, run)
    anonymization = LgpdAnonymization.find_or_initialize_by(account_id: @account.id, contact_id: contact_id)
    anonymization.assign_attributes(source: 'retention', status: 'pending', reason: nil, requested_by: nil) if anonymization.new_record?
    anonymization.save! if anonymization.new_record?
    run.items_processed += 1 if Lgpd::AnonymizationRunner.new(anonymization).perform
  rescue StandardError
    run.add_detail(:failed)
  end
end
