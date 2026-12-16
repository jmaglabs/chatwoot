# Shared bits of the follow-up jobs.
module Crm::Followups::Jobs
  def self.give_up(run_id, error)
    Rails.logger.error("[CRM follow-ups] run #{run_id} failed: #{error.class}: #{error.message}")
    run = CrmFollowupRun.find_by(id: run_id)
    Crm::Followups::Runner.new(run).fail!('error') if run&.active?
  end
end
