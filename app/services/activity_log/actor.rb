# Who did a row of the activity log.
#   type: person | ai | automation
#   id:   the user or the AI agent, when it is known
#   name: nil when the screen names it (a platform administrator, the team of AIs, "Automação")
ActivityLog::Actor = Struct.new(:type, :id, :name, keyword_init: true) do
  def self.person(user)
    user && new(type: 'person', id: user.id, name: user.available_name)
  end

  def self.ai(agent = nil)
    new(type: 'ai', id: agent&.id, name: agent&.name)
  end

  def self.automation(name = nil)
    new(type: 'automation', name: name)
  end
end
