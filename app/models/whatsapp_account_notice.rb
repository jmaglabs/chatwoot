# == Schema Information
#
# Table name: whatsapp_account_notices
#
#  id                  :bigint           not null, primary key
#  active              :boolean          default(TRUE), not null
#  data                :jsonb            not null
#  expires_at          :datetime
#  kind                :string(60)       not null
#  notified_at         :datetime
#  occurred_at         :datetime         not null
#  state               :string(120)      not null
#  subject             :string(120)      not null
#  created_at          :datetime         not null
#  updated_at          :datetime         not null
#  account_id          :bigint           not null
#  business_account_id :string(64)       not null
#  phone_number_id     :string(64)       default(""), not null
#
# Indexes
#
#  index_whatsapp_account_notices_uniqueness  (account_id,business_account_id,phone_number_id,subject) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#

# Last state Meta sent about one subject of a WhatsApp account: a template's status, quality or
# category, a restriction, a block, the sending limit. Written by Whatsapp::AccountEvents::Notifier,
# which e-mails the administrators when the state changes. The Health tab of the inbox shows the
# active ones. `phone_number_id` is empty when the notice is about the whole WhatsApp account.
class WhatsappAccountNotice < ApplicationRecord
  VISIBLE_FOR = 30.days

  belongs_to :account

  validates :business_account_id, :subject, :kind, presence: true

  scope :visible, lambda {
    where(active: true).where(occurred_at: VISIBLE_FOR.ago..).where('expires_at IS NULL OR expires_at > ?', Time.current)
  }

  def self.for_channel(channel)
    where(account_id: channel.account_id, business_account_id: channel.provider_config['business_account_id'].to_s,
          phone_number_id: ['', channel.provider_config['phone_number_id'].to_s])
  end

  # What the Health tab of the inbox shows.
  def self.cards_for(channel)
    for_channel(channel).visible.order(occurred_at: :desc).limit(50).map do |notice|
      { id: notice.id, title: notice.text.title, body: notice.text.body, occurred_at: notice.occurred_at.iso8601 }
    end
  end

  def text
    Whatsapp::AccountEvents::NoticeText.new(kind, data)
  end
end
