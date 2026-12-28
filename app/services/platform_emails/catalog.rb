# The emails that Super Admin > Monitor > Email audit records. Only the mailers listed here are recorded: conversation
# emails belong to each account and stay out. A new mailer must be added here or to the list in the catalog spec.
module PlatformEmails::Catalog
  SMTP_TEST = 'smtp_test'.freeze
  OTHER = 'system_notice'.freeze

  # Mailer => the kind of all its emails, or the kind of each action.
  MAILERS = {
    'Devise::Mailer' => {
      'confirmation_instructions' => 'user_confirmation',
      'reset_password_instructions' => 'password_reset',
      'password_change' => 'password_changed',
      'email_changed' => 'email_changed'
    },
    'EmailDeliveryTestMailer' => 'delivery_test',
    'AdministratorNotifications::ChannelNotificationsMailer' => 'channel_disconnected',
    'AdministratorNotifications::IntegrationsNotificationMailer' => 'integration_disconnected',
    'AdministratorNotifications::AccountNotificationMailer' => {
      'account_deletion_user_initiated' => 'account_deletion_scheduled',
      'account_deletion_for_inactivity' => 'account_deletion_scheduled',
      'contact_import_complete' => 'contact_import',
      'contact_import_failed' => 'contact_import',
      'contact_export_complete' => 'data_export',
      'data_export_complete' => 'data_export',
      'automation_rule_disabled' => 'automation_disabled'
    },
    'AdministratorNotifications::AccountComplianceMailer' => 'account_deleted',
    'AdministratorNotifications::GoogleAdsMailer' => 'integration_disconnected',
    'AdministratorNotifications::MetaCapiMailer' => 'meta_capi_alert',
    'AdministratorNotifications::SocialMailer' => 'social_publication_failed',
    'AdministratorNotifications::WhatsappAccountMailer' => 'whatsapp_account_notice',
    'DatabaseBackupMailer' => OTHER
  }.freeze

  KINDS = %w[
    user_invitation user_confirmation email_change_confirmation password_reset password_changed email_changed
    smtp_test delivery_test channel_disconnected integration_disconnected automation_disabled contact_import data_export
    account_deletion_scheduled account_deleted meta_capi_alert social_publication_failed whatsapp_account_notice
  ].push(OTHER).freeze

  # nil when the mailer is not recorded. user: who a Devise email is about.
  def self.kind_for(mailer_name, action, user = nil)
    actions = MAILERS[mailer_name]
    return actions unless actions.is_a?(Hash)
    return confirmation_kind(user) if user && action == 'confirmation_instructions'

    actions.fetch(action, OTHER)
  end

  # The same email invites a user, confirms a sign up or confirms a new address, as in its template.
  def self.confirmation_kind(user)
    return 'email_change_confirmation' if user.unconfirmed_email.present?

    invitation_account_id(user) ? 'user_invitation' : 'user_confirmation'
  end

  def self.invitation_account_id(user)
    return if user.confirmed?

    account_user = user.account_users.first
    account_user.account_id if account_user&.inviter
  end
end
