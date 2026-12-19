# Warns the Super Admins when the off-site copy or its monthly check fails: the red badge in
# Super Admin > Saúde da instância (from Status), the error tracker and one e-mail a day per kind
# when the installation has SMTP.
module DatabaseBackups::Alert
  module_function

  def failure!(kind, message, now: Time.current)
    ChatwootExceptionTracker.new(Error.new("#{kind}: #{message}")).capture_exception
    return if DatabaseBackups::Status.read.public_send(kind)['alert_sent_on'] == now.to_date.iso8601

    recipients = SuperAdmin.where.not(email: [nil, '']).pluck(:email)
    return if recipients.empty?

    DatabaseBackupMailer.failure(recipients, kind.to_s, message).deliver_later
    DatabaseBackups::Status.record(kind, alert_sent_on: now.to_date.iso8601)
  end

  class Error < StandardError; end
end
