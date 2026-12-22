# O lead da pessoa e as mudanças de situação e temperatura.
module DataExports::Person::LeadRecords
  def lead_marks
    owned(CrmLeadMark).includes(:marked_by, :unmarked_by).map do |mark|
      { active: mark.active, status: mark.status, status_changed_at: mark.status_changed_at, temperature: mark.temperature,
        origin: mark.origin, origin_name: mark.origin_name, marked_at: mark.marked_at,
        marked_by: mark.marked_by&.available_name, unmarked_at: mark.unmarked_at, unmarked_by: mark.unmarked_by&.available_name }
    end
  end

  def lead_changes
    owned(CrmLeadChange).includes(:user).map do |change|
      { changed_at: change.changed_at, field: change.field, from: change.from_value, to: change.to_value,
        reason: change.reason, details: change.reason_text, agent: change.user&.available_name }
    end
  end
end
