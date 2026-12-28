# "Stop sending" rules for automated messages (Crm::Outbound): the account
# emergency pause (CrmSendSetting#paused) and contacts that asked not to get
# automated messages (CrmContactOptOut). Human agent messages never check this,
# except for the blacklist (ContactBlacklist), which stops every message.
# Marketing (campaigns and the follow-ups they start) also stops for who asked it on WhatsApp
# (WhatsappMarketingPreference) and while the AI suspects spam or another robot (CrmAiHandoff.unwanted?).
#
#   Crm::SendStop.blocked_reason(conversation) # => "account_paused", "contact_opted_out" or nil
#   Crm::SendStop.blocked_reason(conversation, marketing: true) # => also "marketing_opted_out" and "unwanted_contact"
#   Crm::SendStop.allowed?(conversation)       # => true / false
#
# Follow-ups, campaigns and AI agents inherit these rules by sending through
# Crm::Outbound; call this directly only to avoid useless work up front.
module Crm::SendStop
  ACCOUNT_PAUSED = 'account_paused'.freeze
  CONTACT_BLACKLISTED = ContactBlacklist::CODE
  CONTACT_OPTED_OUT = 'contact_opted_out'.freeze
  MARKETING_OPTED_OUT = 'marketing_opted_out'.freeze
  UNWANTED_CONTACT = 'unwanted_contact'.freeze

  module_function

  def blocked_reason(conversation, marketing: false)
    return if conversation.nil?
    return ACCOUNT_PAUSED if CrmSendSetting.paused?(conversation.account_id)
    return CONTACT_BLACKLISTED if ContactBlacklist.blocked?(conversation.contact)
    return CONTACT_OPTED_OUT if CrmContactOptOut.opted_out?(conversation.contact_id)

    marketing_blocked_reason(conversation) if marketing
  end

  def marketing_blocked_reason(conversation)
    return MARKETING_OPTED_OUT if WhatsappMarketingPreference.opted_out?(conversation.contact_id)

    UNWANTED_CONTACT if CrmAiHandoff.unwanted?(conversation)
  end

  # Whether a queued message is marketing: from a funnel campaign, the first contact of the
  # Equipe de IA (Qualificador), or a follow-up a campaign started.
  def marketing?(source_type, source_id)
    return true if [CrmCampaign::OUTBOUND_SOURCE, 'ai_team'].include?(source_type.to_s)

    source_type.to_s == 'followup' && CrmFollowupRun.where(id: source_id).pick(:start_reason) == 'campaign'
  end

  def allowed?(conversation)
    blocked_reason(conversation).nil?
  end
end
