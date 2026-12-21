# == Schema Information
#
# Table name: inbound_webhook_jobs
#
#  id                          :bigint           not null, primary key
#  error_type                  :string
#  state                       :integer          default("queued"), not null
#  created_at                  :datetime         not null
#  updated_at                  :datetime         not null
#  inbound_webhook_delivery_id :bigint           not null
#  job_id                      :string           not null
#
# Indexes
#
#  index_inbound_webhook_jobs_on_inbound_webhook_delivery_id  (inbound_webhook_delivery_id)
#  index_inbound_webhook_jobs_on_job_id                       (job_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (inbound_webhook_delivery_id => inbound_webhook_deliveries.id) ON DELETE => cascade
#
class InboundWebhookJob < ApplicationRecord
  belongs_to :inbound_webhook_delivery, inverse_of: :inbound_webhook_jobs

  enum :state, { queued: 0, processing: 1, processed: 2, failed: 3, ignored: 4 }
end
