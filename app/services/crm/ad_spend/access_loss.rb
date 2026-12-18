# An ad account that can no longer be read: keeps why and tells the
# administrators once. `access_alerted_at` is apart from the status, which also
# changes with limits and timeouts, and is cleared only by a reading that worked.
# - The token stopped working (refused, or without `ads_read`): one e-mail for
#   the whole account.
# - Only this ad account was refused: one e-mail for it. Others lost together,
#   read one after the other, do not send more.
class Crm::AdSpend::AccessLoss
  TOGETHER = 1.hour
  MAILERS = {
    'meta' => 'AdministratorNotifications::MetaCapiMailer',
    'google' => 'AdministratorNotifications::GoogleAdsMailer'
  }.freeze

  def initialize(ad_account, connection)
    @ad_account = ad_account
    @connection = connection
    @token = connection.ads_credential
  end

  # The saved check already says this token does not read ads: the platform is not asked.
  def unusable_token
    stop(in_account_language { @connection.ads_refusal_reason }, whole_account: true)
  end

  # The platform refused this reading.
  def refused(error)
    stop(error.message.presence, whole_account: error.reason == :token_refused) do
      @connection.record_token_check(status: 'invalid', error: error.message) if error.reason == :token_refused
    end
  end

  private

  # The lock also keeps two readings at the same time from sending two e-mails.
  def stop(reason, whole_account:)
    tell = false
    replaced = @connection.with_lock do
      # Refused with the old token: the new one was not tried yet.
      next true if @connection.ads_credential != @token

      yield if block_given?
      @ad_account.record_sync('access_lost', error: reason)
      tell = first_notice?(whole_account)
      false
    end
    return :more if replaced

    send_email(whole_account ? reason : [@ad_account.name, reason].compact.join(': ')) if tell
    :stopped
  end

  def first_notice?(whole_account)
    chosen = CrmAdAccount.on_platform(@ad_account.platform).enabled.where(account_id: @ad_account.account_id)
    affected = whole_account ? chosen : chosen.where(id: @ad_account.id)
    told_now = !whole_account && chosen.exists?(access_alerted_at: TOGETHER.ago..)
    marked = affected.where(access_alerted_at: nil).update_all(access_alerted_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    marked.positive? && !told_now
  end

  def in_account_language(&)
    I18n.with_locale(@ad_account.account.locale, &)
  end

  def send_email(message)
    mailer = MAILERS.fetch(@ad_account.platform).constantize
    mailer.with(account: @ad_account.account).alert('ads_stopped', message).deliver_later
  end
end
