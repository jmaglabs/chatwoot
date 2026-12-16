# "Stop sending" rules for automated messages (Crm::Outbound): the account
# emergency pause (CrmSendSetting#paused) and contacts that asked not to get
# automated messages (CrmContactOptOut). Human agent messages never check this.
#
#   Crm::SendStop.blocked_reason(conversation) # => "account_paused", "contact_opted_out" or nil
#   Crm::SendStop.allowed?(conversation)       # => true / false
#
# Follow-ups, campaigns and AI agents inherit these rules by sending through
# Crm::Outbound; call this directly only to avoid useless work up front.
module Crm::SendStop
  ACCOUNT_PAUSED = 'account_paused'.freeze
  CONTACT_OPTED_OUT = 'contact_opted_out'.freeze

  module_function

  def blocked_reason(conversation)
    return if conversation.nil?
    return ACCOUNT_PAUSED if CrmSendSetting.paused?(conversation.account_id)
    return CONTACT_OPTED_OUT if CrmContactOptOut.opted_out?(conversation.contact_id)

    nil
  end

  def allowed?(conversation)
    blocked_reason(conversation).nil?
  end
end
