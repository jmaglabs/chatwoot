# The people and the AI agents of the account, for the "Quem fez" filter.
class ActivityLog::Authors
  def self.of(account)
    people = account.users.map { |user| { id: user.id, name: user.available_name } }
    agents = CrmAiAgent.where(account_id: account.id).order(:name).pluck(:id, :name)
    { people: people.sort_by { |person| person[:name].downcase }, agents: agents.map { |id, name| { id: id, name: name } } }
  end
end
