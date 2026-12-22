# == Schema Information
#
# Table name: crm_lead_marks
#
#  id                   :bigint           not null, primary key
#  active               :boolean          default(TRUE), not null
#  estimated_value_cents :bigint
#  expected_close_on    :date
#  interest             :string(255)
#  lost_reason          :string(20)
#  lost_reason_text     :string(255)
#  marked_at            :datetime         not null
#  next_step            :string(255)
#  next_step_at         :datetime
#  origin               :string(20)       not null
#  origin_name          :string(120)
#  previous_status      :string(20)
#  status               :string(20)       default("new"), not null
#  status_changed_at    :datetime
#  last_contact_message_at :datetime
#  temperature          :string(10)
#  temperature_auto     :boolean          default(FALSE), not null
#  temperature_changed_at :datetime
#  unmarked_at          :datetime
#  created_at           :datetime         not null
#  updated_at           :datetime         not null
#  account_id           :bigint           not null
#  contact_id           :bigint           not null
#  lead_source_id       :bigint
#  marked_by_id         :bigint
#  rule_id              :bigint
#  status_changed_by_id :bigint
#  status_task_id       :bigint
#  unmarked_by_id       :bigint
#
# Indexes
#
#  index_crm_lead_marks_on_account_and_next_step                (account_id,next_step_at)
#  index_crm_lead_marks_on_account_id_and_active_and_marked_at  (account_id,active,marked_at)
#  index_crm_lead_marks_on_account_status_and_date              (account_id,status,status_changed_at)
#  index_crm_lead_marks_on_contact_id                           (contact_id) UNIQUE
#  index_crm_lead_marks_on_status_task_id                       (status_task_id)
#  index_crm_lead_marks_on_temperature_and_date                 (temperature,temperature_changed_at)
#
# The "lead" mark of a contact, with where it came from. There is no separate
# lead record: no contact, no lead. An inactive mark is a contact someone
# unmarked by hand; rules never mark it again, only a person can.
#
#   CrmLeadMark.mark_by_rule!(contact, rule)   # => mark, or nil when it already had one
#   CrmLeadMark.mark_by_lead_source!(contact, source, rule: rule)
#   CrmLeadMark.mark_manually!(contact, user)
#   CrmLeadMark.mark_by_prospector!(contact, 'Dentistas em Campinas')
#   CrmLeadMark.unmark!(contact, user)
class CrmLeadMark < ApplicationRecord
  include CrmLeadPipeline
  include CrmLeadRecord

  ORIGINS = %w[rule manual lead_source prospector].freeze

  belongs_to :account
  belongs_to :contact, inverse_of: :crm_lead_mark
  belongs_to :rule, class_name: 'CrmLeadRule', optional: true
  belongs_to :lead_source, class_name: 'CrmLeadSource', optional: true
  belongs_to :marked_by, class_name: 'User', optional: true
  belongs_to :unmarked_by, class_name: 'User', optional: true

  validates :origin, inclusion: { in: ORIGINS }
  validates :origin_name, length: { maximum: 120 }
  validates :marked_at, presence: true
  validate :contact_in_account

  scope :active, -> { where(active: true) }

  class << self
    def mark_by_rule!(contact, rule, ad_headline: nil)
      return if exists?(contact_id: contact.id)

      mark = create_or_find_by!(contact_id: contact.id) do |record|
        attributes = rule_attributes(rule, ad_headline: ad_headline)
        record.assign_attributes(attributes.merge(account_id: contact.account_id, marked_at: Time.current))
      end
      mark if mark.previously_new_record?
    end

    # A lead received by a lead source; the rule is the first one that acted
    # on it, when there was one.
    def mark_by_lead_source!(contact, source, rule: nil)
      return if exists?(contact_id: contact.id)

      mark = create_or_find_by!(contact_id: contact.id) do |record|
        record.assign_attributes(account_id: contact.account_id, marked_at: Time.current, origin: 'lead_source',
                                 origin_name: source.name.to_s.truncate(120), lead_source_id: source.id, rule_id: rule&.id)
      end
      mark if mark.previously_new_record?
    end

    # Where a mark made by the rule comes from. The name is kept so the origin
    # still reads well after the rule or the lead source is deleted. A rule of
    # WhatsApp ads adds the title of the ad the contact answered, when known.
    def rule_attributes(rule, ad_headline: nil)
      source = rule.lead_source if rule.condition_type == 'lead_source'
      headline = ad_headline.to_s.squish.presence if rule.condition_type == 'whatsapp_ad'
      name = [(source || rule).name, headline].compact.join(' · ').truncate(120)
      { origin: source ? 'lead_source' : 'rule', origin_name: name, rule_id: rule.id, lead_source_id: source&.id }
    end

    # A lead found by the AI prospecting (Agentes de IA), with the name of the
    # search it came from. It starts as "new" and without temperature. user: the
    # person who created it from Leads > Buscar empresas (nil for the AI).
    def mark_by_prospector!(contact, name, user: nil)
      return if exists?(contact_id: contact.id)

      mark = create_or_find_by!(contact_id: contact.id) do |record|
        record.assign_attributes(account_id: contact.account_id, marked_at: Time.current, origin: 'prospector',
                                 origin_name: name.to_s.squish.truncate(120).presence, marked_by: user_record(user))
      end
      mark if mark.previously_new_record?
    end

    def mark_manually!(contact, user)
      mark = create_or_find_by!(contact_id: contact.id) do |record|
        record.assign_attributes(manual_attributes(contact, user))
      end
      return mark if mark.active

      mark.update!(manual_attributes(contact, user))
      # Marking a lost lead again is reopening it.
      mark.lost? ? mark.change_status!('new', user: user) : mark
    end

    # Does nothing when the contact is not a lead.
    def unmark!(contact, user)
      mark = active.find_by(contact_id: contact.id)
      mark&.update!(active: false, unmarked_by: user_record(user), unmarked_at: Time.current)
    end

    private

    def manual_attributes(contact, user)
      { account_id: contact.account_id, active: true, origin: 'manual', origin_name: nil, rule_id: nil, lead_source_id: nil,
        marked_by: user_record(user), marked_at: Time.current, unmarked_by: nil, unmarked_at: nil }
    end

    def user_record(user)
      user if user.is_a?(User)
    end
  end

  # Name of the rule or lead source, or who marked by hand. A WhatsApp ad rule
  # also shows the title of the ad kept in origin_name.
  def origin_label
    return marked_by&.available_name if origin == 'manual'

    record = origin == 'rule' ? rule : lead_source
    return origin_name if record.nil?

    [record.name, ad_headline_in_origin].compact.join(' · ')
  end

  private

  def ad_headline_in_origin
    return unless origin == 'rule' && rule&.condition_type == 'whatsapp_ad'

    origin_name.to_s.partition(' · ').last.presence
  end

  def contact_in_account
    return if contact.nil? || contact.account_id == account_id

    errors.add(:contact_id, I18n.t('crm_leads.errors.contact_not_in_account'))
  end
end
