# Whether the number is still tied to another calling system through SIP, read from the
# settings of the number at Meta ({ 'calling' => { 'sip' => { 'status' => ..., 'servers' => [...] } } }).
#
# With SIP on, Meta signals the calls only by SIP: the Graph API (used here) does not work and the
# `calls` webhooks are not sent by default. Servers kept with SIP off do not get in the way.
# Only the server names leave this class: never credentials nor Meta's raw answer.
class Whatsapp::VoiceCalls::SipStatus
  # Reads the settings at Meta once. False when they cannot be read: a failed check never blocks calls.
  def self.active_at_meta?(channel)
    return false if channel.provider_config.values_at('api_key', 'phone_number_id').any?(&:blank?)

    new(Whatsapp::VoiceCalls::ApiClient.new(channel).calling_settings).enabled?
  rescue Whatsapp::VoiceCalls::ApiClient::Error
    false
  end

  def initialize(settings)
    calling = settings['calling'] if settings.is_a?(Hash)
    sip = calling['sip'] if calling.is_a?(Hash)
    @sip = sip.is_a?(Hash) ? sip : {}
  end

  def enabled?
    @sip['status'].to_s.casecmp?('ENABLED')
  end

  def servers
    Array.wrap(@sip['servers']).filter_map { |server| server['hostname'].presence if server.is_a?(Hash) }.uniq
  end

  def payload
    { enabled: enabled?, servers: servers }
  end
end
