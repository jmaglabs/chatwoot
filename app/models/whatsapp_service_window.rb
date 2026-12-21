# The WhatsApp customer service window of a customer with one of our numbers (contact_inbox).
# Only events of the customer move last_customer_window_activity_at, and it only goes forward.
# One per contact_inbox (unique index; the recorder relies on it when two webhooks create it together).
# Written by Whatsapp::ServiceWindow::Recorder, read by Whatsapp::ServiceWindow::State.
# == Schema Information
#
# Table name: whatsapp_service_windows
#
#  id                                :bigint           not null, primary key
#  free_entry_point_expires_at       :datetime
#  free_entry_point_expiry_from_meta :boolean          default(FALSE), not null
#  free_entry_point_started_at       :datetime
#  last_activity_type                :string(40)
#  last_ad_interaction_at            :datetime
#  last_customer_window_activity_at  :datetime
#  created_at                        :datetime         not null
#  updated_at                        :datetime         not null
#  account_id                        :bigint           not null
#  contact_inbox_id                  :bigint           not null
#  free_entry_point_meta_id          :string(120)
#  inbox_id                          :bigint           not null
#
# Indexes
#
#  index_whatsapp_service_windows_on_account_id        (account_id)
#  index_whatsapp_service_windows_on_contact_inbox_id  (contact_inbox_id) UNIQUE
#  index_whatsapp_service_windows_on_inbox_id          (inbox_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (contact_inbox_id => contact_inboxes.id) ON DELETE => cascade
#  fk_rails_...  (inbox_id => inboxes.id) ON DELETE => cascade
#
class WhatsappServiceWindow < ApplicationRecord
  belongs_to :account
  belongs_to :inbox
  belongs_to :contact_inbox
end
