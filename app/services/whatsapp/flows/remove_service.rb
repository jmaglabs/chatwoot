# "Apagar" of the Flow screen. Meta only deletes drafts, so:
#
#   draft                          deleted on Meta and here
#   published, throttled, blocked  deprecated on Meta (no way back), then hidden here
#   deprecated                     hidden here, no call to Meta
#
# When Meta refuses, the error goes up and nothing changes here. A hidden Flow
# keeps its record: the sync skips it, and answers that still arrive keep their
# labels and the copy to the contact. The lead rules that use the Flow are
# turned off and lose it, like when a label or inbox is deleted.
# Returns the names of the lead rules that were turned off.
class Whatsapp::Flows::RemoveService
  def initialize(flow:, client:)
    @flow = flow
    @client = client
  end

  def perform
    remove_on_meta
    ActiveRecord::Base.transaction do
      names = turn_off_lead_rules
      @flow.draft? ? @flow.destroy! : hide
      names
    end
  end

  private

  def remove_on_meta
    return @client.delete_flow(@flow.flow_id) if @flow.draft?

    deprecate if @flow.deprecatable?
  end

  # The status here can be old: a Flow already deprecated on Meta (there, or by
  # a call whose answer was lost) is refused again, but is what we wanted.
  # Saved at once, so Meta's webhook about it finds that the administrator did it.
  def deprecate
    begin
      @client.deprecate(@flow.flow_id)
    rescue Whatsapp::Flows::ApiClient::Error
      raise unless deprecated_on_meta?
    end
    @flow.update_columns(status: 'DEPRECATED') # rubocop:disable Rails/SkipsModelValidations
  end

  def deprecated_on_meta?
    @client.flow(@flow.flow_id)['status'] == 'DEPRECATED'
  rescue Whatsapp::Flows::ApiClient::Error
    false
  end

  # Meta already changed: an old rule with another invalid field cannot stop this.
  def turn_off_lead_rules
    @flow.lead_rules.active.order(:id).map do |rule|
      rule.active = false
      rule.save!(validate: false)
      rule.name
    end
  end

  def hide
    @flow.lead_rules.update_all(whatsapp_flow_id: nil) # rubocop:disable Rails/SkipsModelValidations
    @flow.assign_attributes(status: 'DEPRECATED', removed_at: Time.current)
    @flow.save!(validate: false)
  end
end
