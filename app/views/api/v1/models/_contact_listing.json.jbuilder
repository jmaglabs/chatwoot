# The contact plus what only the lists show.
json.partial! 'api/v1/models/contact', formats: [:json], resource: resource,
                                       with_contact_inboxes: defined?(with_contact_inboxes) && with_contact_inboxes,
                                       with_crm_lead: defined?(with_crm_lead) && with_crm_lead
json.labels resource.labels.map(&:name)
# Presence changes live in the browser, so the answer has the situation for each case.
json.situations do
  json.online resource.situation(online: true)
  json.offline resource.situation(online: false)
end
