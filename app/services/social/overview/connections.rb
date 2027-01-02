# The profiles behind the numbers of the overview and whether each one still answers ('ok') or asks to be connected
# again ('reconnect'), told by what is kept here: nothing is asked to the networks.
#
#   connections   kind 'inbox' (Instagram and pages of Facebook the person works with), 'google' (profiles of Google
#                 Business, for who answers the reviews) and 'ads' (ad accounts, for the administrators)
#   missing       what an administrator could still connect: 'instagram', 'facebook', 'google' and 'ads'
class Social::Overview::Connections
  def initialize(scope)
    @scope = scope
  end

  def perform
    { connections: inboxes + google + ads, missing: missing }
  end

  private

  def inboxes
    @scope.inboxes.map do |inbox|
      { kind: 'inbox', **SocialPresenter.inbox(inbox).slice(:id, :name, :label, :network), state: state(!inbox.channel.reauthorization_required?) }
    end
  end

  def google
    @scope.google_profiles.map do |profile|
      { kind: 'google', **SocialPresenter.google_profile(profile).slice(:id, :name, :label, :network), state: state(profile.working?) }
    end
  end

  def ads
    @scope.ad_accounts.select(&:enabled).map do |item|
      { kind: 'ads', id: item.id, name: item.name.presence || item.external_id, label: item.name.presence || item.external_id,
        network: "#{item.platform}_ads", state: state(item.sync_status != 'access_lost') }
    end
  end

  def state(working)
    working ? 'ok' : 'reconnect'
  end

  def missing
    return [] unless @scope.administrator?

    networks = @scope.networks.values
    { 'instagram' => module?('channel_instagram') && networks.exclude?('instagram'),
      'facebook' => module?('channel_facebook') && networks.exclude?('facebook'),
      'google' => @scope.google_profiles.empty? && GoogleBusiness::Login.new.configured?,
      'ads' => @scope.ads? && @scope.ad_accounts.empty? }.select { |_, wanted| wanted }.keys
  end

  def module?(name)
    AccountModules.enabled?(@scope.account, name)
  end
end
