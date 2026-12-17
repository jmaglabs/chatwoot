# Namespace of the "External contact lookup" integration.
module Integrations::ExternalContactLookup
  # The access token is only stored when Active Record Encryption is configured.
  # Kept in one place so specs can stub it without stubbing Chatwoot.encryption_configured?,
  # which other models read once, when they are first loaded.
  def self.available?
    Chatwoot.encryption_configured?
  end
end
