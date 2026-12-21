# One row per email sent by the platform itself (see PlatformEmails::Catalog); retries of the same email update the row.
# The body, the subject, the links and the text of the errors are never saved.
# == Schema Information
#
# Table name: platform_email_deliveries
#
#  id           :bigint           not null, primary key
#  attempts     :integer          default(1), not null
#  delivery_key :string(64)       not null
#  kind         :string(40)       not null
#  reason       :string(40)
#  recipients   :text             default(""), not null
#  sender       :string
#  server_code  :string(20)
#  smtp_source  :string(20)
#  state        :integer          not null
#  created_at   :datetime         not null
#  updated_at   :datetime         not null
#  account_id   :bigint
#  message_id   :string
#
# Indexes
#
#  index_platform_email_deliveries_on_created_at    (created_at)
#  index_platform_email_deliveries_on_delivery_key  (delivery_key) UNIQUE
#
class PlatformEmailDelivery < ApplicationRecord
  self.filter_attributes += [:recipients]

  # skipped: there was no email server to send it.
  enum :state, { sent: 0, failed: 1, skipped: 2 }
end
