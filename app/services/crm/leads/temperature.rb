# Automatic temperature of the leads of an account ("Temperatura automática",
# on by default, in Leads › Regras de leads). Like the lead scoring with decay of
# the big CRMs, but with three simple steps the team can read:
#
#   heat  a message of the contact, or a lead that arrives through a lead
#         source (a form), makes an open lead hot
#   cool  a hot lead with no news for `hot_days` days becomes warm; a warm one,
#         `warm_days` days later, becomes cold (Crm::Leads::CoolTemperatureJob)
#
# "No news" counts from the last message of the contact or the last change of
# temperature, by a person or by the system: a person who sets "warm" by hand
# sees it go cold only after `warm_days` days without a message. Customers and
# lost leads are never touched. Every change is written to the history with a
# reason (auto_message, auto_lead_source, auto_cooling) and no person.
module Crm::Leads::Temperature
  DEFAULTS = { enabled: true, hot_days: 3, warm_days: 7 }.freeze
  HOT_DAYS_RANGE = (1..90)
  WARM_DAYS_RANGE = (1..180)
  REASON_MESSAGE = 'auto_message'.freeze
  REASON_LEAD_SOURCE = 'auto_lead_source'.freeze
  REASON_COOLING = 'auto_cooling'.freeze
  COOLS_TO = { 'hot' => 'warm', 'warm' => 'cold' }.freeze
  BATCH_LIMIT = 1000
  CLOCK_SQL = 'COALESCE(GREATEST(crm_lead_marks.temperature_changed_at, crm_lead_marks.last_contact_message_at), ' \
              'crm_lead_marks.updated_at)'.freeze

  module_function

  def settings(account)
    settings = account.settings || {}
    {
      enabled: settings['lead_temperature_auto'] != false,
      hot_days: setting_in(settings['lead_temperature_hot_days'], HOT_DAYS_RANGE, :hot_days),
      warm_days: setting_in(settings['lead_temperature_warm_days'], WARM_DAYS_RANGE, :warm_days)
    }
  end

  def enabled?(account)
    settings(account)[:enabled] && AccountModules.enabled?(account, 'crm_leads')
  end

  # The contact wrote: keep the moment (it counts as news even when the
  # automatic temperature is off) and warm the lead up.
  def message_received(contact, message)
    mark = CrmLeadMark.active.find_by(contact_id: contact.id)
    return if mark.nil?

    at = message.created_at || Time.current
    mark.update_columns(last_contact_message_at: at) if mark.last_contact_message_at.nil? || mark.last_contact_message_at < at # rubocop:disable Rails/SkipsModelValidations
    heat!(mark, REASON_MESSAGE)
  end

  def lead_received(contact)
    mark = CrmLeadMark.active.find_by(contact_id: contact.id)
    heat!(mark, REASON_LEAD_SOURCE) if mark
  end

  def heat!(mark, reason)
    return unless mark.open_lead? && mark.temperature != 'hot' && enabled?(mark.account)

    mark.change_temperature!('hot', reason: reason)
  end

  # Hot leads first, so a lead that just became warm is not cooled again in the same run.
  def cool_account(account, now: Time.current)
    config = settings(account)
    return 0 unless config[:enabled] && AccountModules.enabled?(account, 'crm_leads')

    { 'hot' => config[:hot_days], 'warm' => config[:warm_days] }.sum do |from, days|
      limit = now - days.days
      due(account, from, limit).count { |mark| cool!(mark, from, limit) }
    end
  end

  def due(account, from, limit)
    CrmLeadMark.active.open_leads.where(account_id: account.id, temperature: from)
               .where("#{CLOCK_SQL} <= ?", limit).order(:id).limit(BATCH_LIMIT).to_a
  end

  # Checked again under the lock: the contact may have written meanwhile.
  def cool!(mark, from, limit)
    mark.with_lock do
      next false unless mark.active && mark.open_lead? && mark.temperature == from && mark.temperature_clock <= limit

      mark.change_temperature!(COOLS_TO[from], reason: REASON_COOLING)
      true
    end
  end

  def setting_in(value, range, key)
    number = Integer(value, exception: false)
    number && range.cover?(number) ? number : DEFAULTS[key]
  end
end
