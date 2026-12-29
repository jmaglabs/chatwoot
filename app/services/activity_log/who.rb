# The choice of "Quem fez": everybody (nil), people, ai, automation, one person (user-12) or one AI agent (agent-3).
class ActivityLog::Who
  FORMAT = /\A(?:(people|ai|automation)|(user|agent)-(\d{1,18}))\z/

  attr_reader :kind, :id

  def self.parse(value)
    group, one, id = FORMAT.match(value.to_s)&.captures
    return new(group) if group
    return if one.nil?

    new(one == 'user' ? 'people' : 'ai', id.to_i)
  end

  def initialize(kind, id = nil)
    @kind = kind
    @id = id
  end

  def people?
    kind == 'people'
  end

  def ai?
    kind == 'ai'
  end

  def automation?
    kind == 'automation'
  end
end
