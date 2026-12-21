# One row per email sent by the platform itself (see PlatformEmails::Catalog); retries of the same email update the row.
# The body, the subject, the links and the text of the errors are never saved.
class PlatformEmailDelivery < ApplicationRecord
  self.filter_attributes += [:recipients]

  # skipped: there was no email server to send it.
  enum :state, { sent: 0, failed: 1, skipped: 2 }
end
