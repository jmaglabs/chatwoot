# What one ad cost in one day, as the platform reported it, in the currency of
# the ad account. Rows are written only by Crm::AdSpend::Sync.
# `external_ad_id` is the id that CrmAd keeps as `source_id`.
# == Schema Information
#
# Table name: crm_ad_spends
#
#  id                   :bigint           not null, primary key
#  ad_name              :string(255)
#  adset_name           :string(255)
#  campaign_name        :string(255)
#  clicks               :bigint           default(0), not null
#  currency             :string(3)        not null
#  date                 :date             not null
#  impressions          :bigint           default(0), not null
#  platform             :string(20)       not null
#  spend                :decimal(15, 4)   default(0.0), not null
#  created_at           :datetime         not null
#  updated_at           :datetime         not null
#  account_id           :bigint           not null
#  ad_account_id        :bigint           not null
#  external_ad_id       :string(64)       not null
#  external_adset_id    :string(64)
#  external_campaign_id :string(64)
#
# Indexes
#
#  index_crm_ad_spends_on_account_id_and_date     (account_id,date)
#  index_crm_ad_spends_on_ad_account_ad_and_date  (ad_account_id,external_ad_id,date) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (ad_account_id => crm_ad_accounts.id) ON DELETE => cascade
#
class CrmAdSpend < ApplicationRecord
  belongs_to :account
  belongs_to :ad_account, class_name: 'CrmAdAccount', inverse_of: :spends
end
