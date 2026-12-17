# Cancels a campaign (administrator): status `cancelled` first, so the job
# stops and anything it is queuing right now is undone by Crm::Campaigns::Processor;
# then the recipients not reached yet, the bubbles still in the outbound queue
# and the follow-up runs it started that are still going.
#
#   Crm::Campaigns::Canceller.new(campaign).cancel!  # => true, or false when there was nothing to cancel
class Crm::Campaigns::Canceller
  REASON = Crm::Campaigns::Processor::CANCEL_REASON

  def initialize(campaign)
    @campaign = campaign
  end

  def cancel!
    cancelled = @campaign.with_lock do
      next false unless @campaign.cancellable?

      # No validations: a campaign whose flow was deleted must still stop.
      now = Time.current
      @campaign.update_columns(status: 'cancelled', finished_at: now, updated_at: now) # rubocop:disable Rails/SkipsModelValidations
      true
    end
    return false unless cancelled

    @campaign.recipients.pending.update_all(status: 'cancelled', updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    Crm::Outbound.cancel(source_type: CrmCampaign::OUTBOUND_SOURCE, source_id: @campaign.id)
    @campaign.active_runs.find_each { |run| Crm::Followups::Runner.new(run).cancel!(REASON) }
    true
  end
end
