module SuperAdmin::EmailAuditsHelper
  EMAIL_STATE_TONES = { 'sent' => :success, 'failed' => :danger, 'skipped' => :warning }.freeze

  def email_audit_state(email)
    render 'badge', label: t("super_admin.email_audits.states.#{email.state}"), tone: EMAIL_STATE_TONES.fetch(email.state)
  end

  def email_audit_reason(email)
    t("super_admin.email_audits.reasons.#{email.reason}") if email.reason
  end

  # The account may have been deleted since: then only its number is left.
  def email_audit_account(email, name)
    return '—' unless email.account_id

    return t('super_admin.email_audits.deleted_account', id: email.account_id) unless name

    link_to("#{name} (#{email.account_id})", super_admin_account_path(email.account_id), class: 'text-n-blue-11 hover:underline')
  end

  def email_audit_time(time)
    l(time, format: t('super_admin.webhook_audits.timestamp_format'))
  end
end
