# Who is handling each conversation of an Atendimento page, for the "quem
# atende" block of its card:
#   assigned_at / assigned_by_name - when the current person got it and who
#     gave it (the activity note Chatwoot writes on every assignment, in the
#     account language: "Atribuído a Ana por João", "João atribuiu a si mesmo
#     essa conversa", "Atribuído a Ana via Vendas por João"). Nil when there is
#     no such note (a conversation assigned before the notes, or by the API
#     without an actor).
#   last_agent_message / last_customer_message - the last public message of a
#     person of the team and of the customer, with when it was sent.
# One query per kind for the whole page.
class Crm::AttendanceWho
  PREVIEW_CHARS = 140
  ASSIGN_KEYS = %w[conversations.activity.assignee.assigned conversations.activity.assignee.self_assigned
                   conversations.activity.team.assigned_with_assignee].freeze
  # The placeholders of those I18n notes.
  ASSIGNEE = '%{assignee_name}'.freeze # rubocop:disable Style/FormatStringToken
  USER = '%{user_name}'.freeze # rubocop:disable Style/FormatStringToken

  def initialize(account, conversations)
    @account = account
    @conversations = conversations
  end

  # conversation id => { assigned_at:, assigned_by_name:, last_agent_message:, last_customer_message: }
  def details
    assignments = assignments_by_conversation
    agent = last_messages(:outgoing, sender_type: 'User')
    customer = last_messages(:incoming)
    @conversations.to_h do |conversation|
      [conversation.id,
       { **assignments.fetch(conversation.id, {}), last_agent_message: agent[conversation.id], last_customer_message: customer[conversation.id] }]
    end
  end

  private

  def last_messages(type, sender_type: nil)
    scope = Message.where(conversation_id: @conversations.map(&:id), message_type: type, private: false)
    scope = scope.where(sender_type: sender_type) if sender_type
    last_ids = scope.unscope(:order).group(:conversation_id).select(Message.arel_table[:id].maximum)
    Message.where(id: last_ids).unscope(:order).includes(:sender).to_h do |message|
      [message.conversation_id, { content: message.content.to_s.squish.truncate(PREVIEW_CHARS),
                                  created_at: message.created_at&.iso8601,
                                  sender_name: type == :outgoing ? message.sender&.try(:name) : nil }]
    end
  end

  def assignments_by_conversation
    assigned = @conversations.select { |conversation| conversation.assignee&.name.present? }
    return {} if assigned.empty?

    notes = assignment_notes(assigned)
    assigned.each_with_object({}) do |conversation, found|
      assignment = last_assignment(notes.fetch(conversation.id, []), conversation.assignee.name.to_s)
      found[conversation.id] = assignment if assignment
    end
  end

  # The newest note that gives the conversation to this person.
  def last_assignment(notes, name)
    notes.each do |content, at|
      by = assigned_by(content, name)
      return { assigned_at: at&.iso8601, assigned_by_name: by } if by
    end
    nil
  end

  # Newest first; only the notes that name one of the people.
  def assignment_notes(assigned)
    names = assigned.map { |conversation| "%#{Message.sanitize_sql_like(conversation.assignee.name.to_s)}%" }.uniq
    Message.where(conversation_id: assigned.map(&:id), message_type: :activity)
           .where(Message.arel_table[:content].matches_any(names))
           .unscope(:order).order(id: :desc).pluck(:conversation_id, :content, :created_at)
           .group_by(&:first).transform_values { |rows| rows.map { |row| row.drop(1) } }
  end

  # Who gave the conversation to this person, when the note says so.
  def assigned_by(content, name)
    templates.each do |template|
      match = pattern(template, name).match(content.to_s)
      next unless match

      return match.names.include?('by') ? match[:by] : name
    end
    nil
  end

  def pattern(template, name)
    @patterns ||= {}
    @patterns[[template, name]] ||= Regexp.new("\\A#{template.split(/(%\{\w+\})/).map { |part| piece(part, name, template) }.join}\\z")
  end

  # A self-assigned note has no assignee in it: the person is the author.
  def piece(part, name, template)
    return Regexp.escape(name) if part == ASSIGNEE
    return template.include?(ASSIGNEE) ? '(?<by>.+)' : Regexp.escape(name) if part == USER
    return '.+' if part.match?(/\A%\{\w+\}\z/)

    Regexp.escape(part)
  end

  # The notes are written in the account language; older ones in English.
  def templates
    @templates ||= locales.flat_map { |locale| ASSIGN_KEYS.map { |key| I18n.t(key, locale: locale, default: nil) } }.compact.uniq
  end

  def locales
    available = I18n.available_locales.map(&:to_s)
    [@account.locale, I18n.default_locale, :en].map(&:to_s).select { |locale| available.include?(locale) }.uniq
  end
end
