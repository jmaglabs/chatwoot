# What Meta's official documentation allows for each event, read on 2026-12-18. This is the ceiling: the Super Admin
# chooses inside it (Settings) and can never go past it.
#
#   allowed: the event may open and renew the window
#   locked:  the choice cannot change (required by Meta, or not allowed or not confirmed by it)
#   basis:   confirmed     = the page in `source` says it
#            not_confirmed = no official page lists it, so it does nothing
#
# To change a rule: read the official page again, update `source` and REVIEWED_ON and only then change `allowed`.
module Whatsapp::ServiceWindow::Policy
  REVIEWED_ON = '2026-12-18'.freeze

  DOCS = 'https://developers.facebook.com/documentation/business-messaging/whatsapp'.freeze
  SOURCES = {
    service_window: "#{DOCS}/messages/send-messages#customer-service-windows",
    calls: "#{DOCS}/calling/pricing#how-calling-changes-the-24-hour-customer-service-window",
    free_entry_point: "#{DOCS}/pricing#free-entry-point-window-fep",
    free_entry_point_messages: "#{DOCS}/pricing/non-template-messages"
  }.freeze

  EVENTS = {
    'customer_message' => { allowed: true, locked: true, basis: :confirmed, source: :service_window },
    'agent_message' => { allowed: false, locked: true, basis: :confirmed, source: :service_window },
    'automation_message' => { allowed: false, locked: true, basis: :confirmed, source: :service_window },
    'template_sent' => { allowed: false, locked: true, basis: :confirmed, source: :service_window },
    'inbound_call_answered' => { allowed: true, locked: false, basis: :confirmed, source: :calls },
    'inbound_call_unanswered' => { allowed: true, locked: false, basis: :confirmed, source: :calls },
    'outbound_call_answered' => { allowed: true, locked: false, basis: :confirmed, source: :calls },
    'outbound_call_unanswered' => { allowed: false, locked: true, basis: :not_confirmed, source: :calls },
    'ad_interaction' => { allowed: false, locked: true, basis: :not_confirmed, source: :service_window },
    'free_entry_point' => { allowed: false, locked: true, basis: :confirmed, source: :free_entry_point_messages }
  }.freeze

  CONFIGURABLE_EVENTS = EVENTS.reject { |_type, rule| rule[:locked] }.keys.freeze

  # Meta gives 24 hours: shorter is safe, longer would let messages go out that Meta refuses (error 131047).
  STANDARD_HOURS = (1..24)
  # Only for what the screen shows: the Free Entry Point is about price. Meta's page says up to 7 days.
  FREE_ENTRY_POINT_HOURS = (1..168)

  module_function

  def rule(event_type)
    EVENTS.fetch(event_type)
  end

  def allowed?(event_type)
    rule(event_type)[:allowed]
  end

  def locked?(event_type)
    rule(event_type)[:locked]
  end

  def source_url(event_type)
    SOURCES.fetch(rule(event_type)[:source])
  end
end
