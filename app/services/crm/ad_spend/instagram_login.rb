# The Unified Login of an Instagram inbox can also carry `ads_read`: then the
# account reads its ad costs with that login, without pasting a token.
# Reads only, and never turns the Conversions API on: that keeps needing its
# own token, the data terms and the switch.
class Crm::AdSpend::InstagramLogin
  def initialize(account, connection: CrmMetaConnection.for(account))
    @account = account
    @connection = connection
  end

  def available?
    AccountModules.enabled?(@account, 'crm_ads') && channels.any?
  end

  # Asks Meta what each login may do and keeps the one that reads ads. Without an
  # answer from Meta, what was known stays.
  def check
    return unless available?

    channel, permission = best_login
    return if channel.nil?

    @connection.update!(ads_channel: channel, ads_login_permission: permission)
    return unless @connection.ads_login && @connection.readable_for_ads?
    return use_granted_ad_accounts if never_chosen?

    Crm::AdSpend::SyncAllJob.enqueue_for(@account.id, platform: 'meta')
  end

  # For the screen; nil when the pasted token already reads ads or there is no such login.
  def details
    return if @connection.pasted_token_reads_ads?

    channel = @connection.ads_login || channels.first
    { inbox_id: channel.inbox.id, inbox_name: channel.inbox.name, status: status(channel) } if channel
  end

  private

  # The ad accounts turned off stay saved, so an administrator who left none on is respected.
  def never_chosen?
    !CrmAdAccount.on_platform('meta').exists?(account_id: @account.id)
  end

  # The person already picked the ad accounts on the Meta screen of the login:
  # the active ones start being read without a second choice here.
  def use_granted_ad_accounts
    selection = Crm::AdSpend::AccountSelection.new(@connection)
    ids = selection.available.select { |item| item[:active] }.pluck(:external_id)
    selection.save(ids) if ids.any?
  rescue Crm::AdSpend::Error => e
    # The choice on the Meta page stays available and shows the reason.
    Rails.logger.warn("[AdSpend] ad accounts of the login not listed for account #{@account.id}: #{e.reason}")
  end

  # The one in use first, so a second login does not take its place.
  def channels
    @channels ||= begin
      in_use, others = @account.instagram_channels.unified_login.joins(:inbox).order(:id).partition { |item| item.id == @connection.ads_channel_id }
      in_use + others
    end
  end

  def best_login
    answers = []
    channels.each do |channel|
      permission = permission_of(channel) || known_permission(channel)
      return [channel, permission] if permission == 'ok'

      answers << [channel, permission] if permission
    end
    answers.first
  end

  # So a time out or a limit at Meta never hands the ads over to another login.
  def known_permission(channel)
    @connection.ads_login_permission if channel.id == @connection.ads_channel_id
  end

  def permission_of(channel)
    result = MetaCapi::Client.new(channel.access_token).get('/me/permissions')
    if result.token_refused?
      channel.authorization_error!
      return 'unchecked'
    end
    return unless result.ok

    MetaCapi::TokenCheck.granted(result.body).include?(MetaCapi::TokenCheck::ADS_PERMISSION) ? 'ok' : 'missing'
  end

  def status(channel)
    return 'expired' if channel.reauthorization_required?

    channel.id == @connection.ads_channel_id ? @connection.ads_login_permission : 'unchecked'
  end
end
