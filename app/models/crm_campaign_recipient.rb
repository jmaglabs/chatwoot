# == Schema Information
#
# Table name: crm_campaign_recipients
#
#  id                  :bigint           not null, primary key
#  error_code          :string(60)
#  status              :string(20)       default("pending"), not null
#  created_at          :datetime         not null
#  updated_at          :datetime         not null
#  account_id          :bigint           not null
#  campaign_id         :bigint           not null
#  contact_id          :bigint
#  conversation_id     :bigint           not null
#  crm_followup_run_id :bigint
#  crm_task_id         :bigint
#
# Indexes
#
#  index_crm_campaign_recipients_on_campaign_and_conversation  (campaign_id,conversation_id) UNIQUE
#  index_crm_campaign_recipients_on_campaign_and_status        (campaign_id,status)
#  index_crm_campaign_recipients_on_contact_id                 (contact_id)
#  index_crm_campaign_recipients_on_conversation_id            (conversation_id)
#  index_crm_campaign_recipients_on_crm_followup_run_id        (crm_followup_run_id)
#  index_crm_campaign_recipients_on_crm_task_id                (crm_task_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (campaign_id => crm_campaigns.id) ON DELETE => cascade
#  fk_rails_...  (contact_id => contacts.id) ON DELETE => cascade
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => cascade
#  fk_rails_...  (crm_followup_run_id => crm_followup_runs.id) ON DELETE => nullify
#  fk_rails_...  (crm_task_id => crm_tasks.id) ON DELETE => nullify
#

# One card (conversation) reached by a funnel campaign. Written as `pending`
# when the campaign starts; Crm::Campaigns::ProcessJob moves it to:
#
#   queued     the message went to the outbound queue (Crm::Outbound decides
#              when it goes out; its final state lives in CrmOutboundMessage)
#   enrolled   the follow-up run started (crm_followup_run_id)
#   skipped    nothing was sent, see error_code (contact_opted_out, contact_blacklisted,
#              marketing_opted_out, account_paused, already_running, flow_inactive, ...)
#   failed     unexpected error
#   cancelled  the campaign was cancelled before its turn
#
# `sent` is never stored: it is read from the outbound queue (Crm::Campaigns::Progress).
class CrmCampaignRecipient < ApplicationRecord
  STATUSES = %w[pending queued sent enrolled skipped failed cancelled].freeze

  belongs_to :account
  belongs_to :campaign, class_name: 'CrmCampaign', inverse_of: :recipients
  belongs_to :crm_task, optional: true
  belongs_to :conversation
  belongs_to :contact, optional: true
  belongs_to :followup_run, class_name: 'CrmFollowupRun', foreign_key: :crm_followup_run_id, optional: true, inverse_of: false

  enum :status, STATUSES.index_by(&:itself)

  validates :error_code, length: { maximum: 60 }
end
