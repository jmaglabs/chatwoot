# Which leads the Qualificador researches for a request: contacts of type lead
# not yet qualified (all of them again when asked "de novo"), the ones the
# Prospector found first and then the newest. "Da última busca" keeps only the
# leads the last search of the Prospector created. Leads in the Lista de
# bloqueio are left out.
#
#   Crm::AiTeam::Qualifier::Leads.new(account, request).pick  # => [Contact, ...] (at most request.count)
class Crm::AiTeam::Qualifier::Leads
  def initialize(account, request)
    @account = account
    @request = request
  end

  def pick
    scope = Contact.where(account_id: @account.id, contact_type: :lead)
    scope = scope.where("NOT (contacts.additional_attributes ? 'qualifier')") unless @request.again
    scope = scope.where(id: last_search_ids) if @request.last_search
    scope.joins('LEFT JOIN crm_lead_marks ON crm_lead_marks.contact_id = contacts.id')
         .order(Arel.sql("CASE WHEN crm_lead_marks.origin = 'prospector' THEN 0 ELSE 1 END, contacts.created_at DESC, contacts.id DESC"))
         .limit(@request.count * 2).to_a
         .reject { |contact| ContactBlacklist.blocked?(contact) }
         .first(@request.count)
  end

  private

  # The contacts the last search of the Prospector created (alone or approved by a person).
  def last_search_ids
    activity = CrmAiTeamActivity.where(account_id: @account.id, agent_kind: 'prospector', kind: %w[proposal action],
                                       status: CrmAiTeamActivity::COUNTED_STATUSES)
                                .order(Arel.sql('COALESCE(decided_at, created_at) DESC, id DESC')).first
    Array(activity&.result.to_h['contact_ids'])
  end
end
