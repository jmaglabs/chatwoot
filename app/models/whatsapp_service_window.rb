# The WhatsApp customer service window of a customer with one of our numbers (contact_inbox).
# Only events of the customer move last_customer_window_activity_at, and it only goes forward.
# One per contact_inbox (unique index; the recorder relies on it when two webhooks create it together).
# Written by Whatsapp::ServiceWindow::Recorder, read by Whatsapp::ServiceWindow::State.
class WhatsappServiceWindow < ApplicationRecord
  belongs_to :account
  belongs_to :inbox
  belongs_to :contact_inbox
end
