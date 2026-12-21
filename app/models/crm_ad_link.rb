# Tracked link of a Google ad: a page of this installation (/l/:slug) whose
# button opens the WhatsApp of an inbox with a ready text and a short code
# (CrmAdLinkClick). The message with the code tells which ad brought the person
# (Crm::Ads::LinkAttribution). Google refuses ads that only redirect to another
# site, so the page shows who the business is and waits for the press.
# == Schema Information
#
# Table name: crm_ad_links
#
#  id                  :bigint           not null, primary key
#  clicks_count        :integer          default(0), not null
#  conversations_count :integer          default(0), not null
#  description         :text
#  message             :text             not null
#  name                :string(100)      not null
#  slug                :string(16)       not null
#  title               :string(100)      not null
#  created_at          :datetime         not null
#  updated_at          :datetime         not null
#  account_id          :bigint           not null
#  inbox_id            :bigint           not null
#
# Indexes
#
#  index_crm_ad_links_on_account_id  (account_id)
#  index_crm_ad_links_on_inbox_id    (inbox_id)
#  index_crm_ad_links_on_slug        (slug) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (inbox_id => inboxes.id) ON DELETE => cascade
#
class CrmAdLink < ApplicationRecord
  MAX_PER_ACCOUNT = 100
  MAX_NAME = 100
  MAX_TITLE = 100
  MAX_DESCRIPTION = 500
  MAX_MESSAGE = 300
  SLUG_LETTERS = [*'a'..'z', *'2'..'9'].without('i', 'l', 'o').freeze
  # What Google fills in on each click ("Final URL suffix" of the ad). The
  # gclid comes by itself when the auto-tagging is on.
  URL_SUFFIX = 'c={campaignid}&g={adgroupid}&ad={creative}'.freeze

  belongs_to :account
  belongs_to :inbox, optional: true # inbox_of_whatsapp says what is wrong
  has_many :clicks, class_name: 'CrmAdLinkClick', foreign_key: :ad_link_id, dependent: :delete_all, inverse_of: :ad_link

  before_validation :strip_texts
  before_validation :set_slug, on: :create

  validates :slug, uniqueness: true
  { name: MAX_NAME, title: MAX_TITLE, message: MAX_MESSAGE }.each do |field, limit|
    validates field, presence: { message: ->(*) { error_text(:"#{field}_blank") } },
                     length: { maximum: limit, message: ->(*) { error_text(:"#{field}_long", max: limit) } }
  end
  validates :description, length: { maximum: MAX_DESCRIPTION, message: ->(*) { error_text(:description_long, max: MAX_DESCRIPTION) } }
  validate :inbox_of_whatsapp, if: -> { new_record? || inbox_id_changed? }
  validate :account_limit, on: :create

  scope :recent_first, -> { order(created_at: :desc, id: :desc) }

  class << self
    def error_text(key, **)
      I18n.t("crm_ad_links.errors.#{key}", **)
    end

    # Link of a page that can open now, or nil.
    def find_open(slug)
      link = includes(:account, inbox: :channel).find_by(slug: slug.to_s)
      link if link && link.phone.present? && AccountModules.enabled?(link.account, 'crm_ads')
    end

    # Only the digits of the WhatsApp number of an inbox, or nil.
    def phone_of(inbox)
      return unless inbox && (inbox.whatsapp? || inbox.twilio_whatsapp?)

      inbox.channel.phone_number.to_s.gsub(/\D/, '').presence
    end
  end

  def phone
    self.class.phone_of(inbox)
  end

  def url
    Rails.application.routes.url_helpers.ad_link_page_url(slug)
  end

  def whatsapp_url(code)
    text = "#{message}\n\nRef: #{code}"
    "https://wa.me/#{phone}?text=#{ERB::Util.url_encode(text)}"
  end

  private

  def strip_texts
    self.name = name.to_s.squish
    self.title = title.to_s.squish
    self.description = description.to_s.strip.presence
    self.message = message.to_s.strip
  end

  def set_slug
    self.slug ||= Array.new(10) { SLUG_LETTERS.sample(random: SecureRandom) }.join
  end

  def inbox_of_whatsapp
    return if inbox && inbox.account_id == account_id && phone.present?

    errors.add(:inbox_id, self.class.error_text(:inbox_invalid))
  end

  def account_limit
    return if account_id.nil? || self.class.where(account_id: account_id).count < MAX_PER_ACCOUNT

    errors.add(:base, self.class.error_text(:too_many, max: MAX_PER_ACCOUNT))
  end
end
