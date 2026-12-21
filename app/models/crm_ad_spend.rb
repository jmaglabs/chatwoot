# What one ad cost in one day, as the platform reported it, in the currency of
# the ad account. Rows are written only by Crm::AdSpend::Sync.
# `external_ad_id` is the id that CrmAd keeps as `source_id`.
class CrmAdSpend < ApplicationRecord
  belongs_to :account
  belongs_to :ad_account, class_name: 'CrmAdAccount', inverse_of: :spends
end
