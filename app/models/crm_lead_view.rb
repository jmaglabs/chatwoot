# == Schema Information
#
# Table name: crm_lead_views
#
#  id         :bigint           not null, primary key
#  filters    :jsonb            not null
#  name       :string(60)       not null
#  shared     :boolean          default(FALSE), not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  account_id :bigint           not null
#  user_id    :bigint           not null
#
# Indexes
#
#  index_crm_lead_views_on_account_id_and_shared   (account_id,shared)
#  index_crm_lead_views_on_account_id_and_user_id  (account_id,user_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (user_id => users.id) ON DELETE => cascade
#

# A saved view of the leads page ("Visões salvas"): its name and the filters
# it applies. Only the values the leads list knows are kept; the person who
# saved it sees it, and everyone in the account sees a shared one.
class CrmLeadView < ApplicationRecord
  logs_activity name: :name

  NAME_LIMIT = 60
  MAX_PER_USER = 30
  FILTER_VALUES = {
    'tab' => %w[open hot warm cold customer lost],
    'lead_origin' => CrmLeadMark::ORIGINS,
    'lead_next_step' => ContactListFinder::LEAD_NEXT_STEPS
  }.freeze

  belongs_to :account
  belongs_to :user

  before_validation :tidy
  validates :name, presence: { message: ->(*) { I18n.t('crm_lead_views.errors.name_blank') } },
                   length: { maximum: NAME_LIMIT, message: ->(*) { I18n.t('crm_lead_views.errors.name_too_long') } }
  validate :known_filters
  validate :within_limit, on: :create

  scope :visible_to, ->(user) { where(user_id: user.id).or(where(shared: true)) }
  scope :ordered, -> { order(Arel.sql('LOWER(crm_lead_views.name)'), :id) }

  def as_json_data
    { id: id, name: name, filters: filters, shared: shared, user_id: user_id,
      user_name: user&.available_name, updated_at: updated_at&.iso8601 }
  end

  private

  def tidy
    self.name = name.to_s.squish
    self.filters = (filters.presence || {}).to_h.transform_keys(&:to_s).transform_values(&:to_s).compact_blank
  end

  def known_filters
    return if filters.all? { |key, value| FILTER_VALUES[key]&.include?(value) }

    errors.add(:filters, I18n.t('crm_lead_views.errors.filters_invalid'))
  end

  def within_limit
    return if CrmLeadView.where(account_id: account_id, user_id: user_id).count < MAX_PER_USER

    errors.add(:base, I18n.t('crm_lead_views.errors.too_many', count: MAX_PER_USER))
  end
end
