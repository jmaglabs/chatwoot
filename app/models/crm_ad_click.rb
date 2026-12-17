# == Schema Information
#
# Table name: crm_ad_clicks
#
#  id              :bigint           not null, primary key
#  clicked_at      :datetime         not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#  ad_id           :bigint           not null
#  contact_id      :bigint
#  conversation_id :bigint
#  ctwa_clid       :string(255)
#  inbox_id        :bigint
#  message_id      :bigint
#
# Indexes
#
#  index_crm_ad_clicks_on_account_id_and_clicked_at  (account_id,clicked_at)
#  index_crm_ad_clicks_on_ad_id_and_clicked_at       (ad_id,clicked_at)
#  index_crm_ad_clicks_on_contact_id                 (contact_id)
#  index_crm_ad_clicks_on_conversation_id            (conversation_id)
#  index_crm_ad_clicks_on_message_id                 (message_id) UNIQUE
#
# One click on an ad: the first message of a person who came from it.
class CrmAdClick < ApplicationRecord
  belongs_to :account
  belongs_to :ad, class_name: 'CrmAd', inverse_of: :clicks, counter_cache: :clicks_count
  belongs_to :message, optional: true
  belongs_to :conversation, optional: true
  belongs_to :contact, optional: true
  belongs_to :inbox, optional: true
end
