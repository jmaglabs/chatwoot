# One press of the button of a tracked link (CrmAdLink), waiting for the message
# that brings its code. It leaves when the message arrives, or after VALID_FOR.
# It says nothing about the person: no IP address, no contact.
# == Schema Information
#
# Table name: crm_ad_link_clicks
#
#  id          :bigint           not null, primary key
#  code        :string(8)        not null
#  gbraid      :string(255)
#  gclid       :string(255)
#  wbraid      :string(255)
#  created_at  :datetime         not null
#  ad_group_id :string(20)
#  ad_link_id  :bigint           not null
#  campaign_id :string(20)
#  creative_id :string(20)
#
# Indexes
#
#  index_crm_ad_link_clicks_on_ad_link_id  (ad_link_id)
#  index_crm_ad_link_clicks_on_code        (code) UNIQUE
#  index_crm_ad_link_clicks_on_created_at  (created_at)
#
# Foreign Keys
#
#  fk_rails_...  (ad_link_id => crm_ad_links.id) ON DELETE => cascade
#
class CrmAdLinkClick < ApplicationRecord
  VALID_FOR = 30.days
  # No letter or number that looks like another.
  CODE_LETTERS = [*'A'..'Z', *'2'..'9'].without('I', 'L', 'O').freeze
  CODE_FORMAT = /\bG[#{CODE_LETTERS.join}]{7}\b/i
  CLICK_IDS = %w[gclid gbraid wbraid].freeze
  # Parameter of CrmAdLink::URL_SUFFIX => column
  PLACE_PARAMS = { c: :campaign_id, g: :ad_group_id, ad: :creative_id }.freeze

  belongs_to :ad_link, class_name: 'CrmAdLink', inverse_of: :clicks, counter_cache: :clicks_count

  scope :waiting, -> { where(created_at: VALID_FOR.ago..) }

  class << self
    # `params`: the ones of the page address. What is not in the shape that
    # Google sends is dropped.
    def record!(ad_link, params)
      place = PLACE_PARAMS.to_h { |param, column| [column, params[param].to_s[/\A\d{1,20}\z/]] }
      click_ids = CLICK_IDS.index_with { |name| params[name].to_s[/\A[\w-]{1,255}\z/] }
      ad_link.clicks.create!(code: new_code, **place, **click_ids.symbolize_keys)
    end

    def codes_in(text)
      text.to_s.scan(CODE_FORMAT).map(&:upcase).uniq.first(3)
    end

    private

    def new_code
      loop do
        code = "G#{Array.new(7) { CODE_LETTERS.sample(random: SecureRandom) }.join}"
        return code unless exists?(code: code)
      end
    end
  end
end
