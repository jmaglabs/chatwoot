# The sources of one type of the activity log (see ActivityLog::Timeline). Rows say what was done, where and by
# whom, with codes the screen translates: never the text of a message, a note or a document.
class ActivityLog::Sources::Base
  WHERE = { conversation: [:contact, :inbox] }.freeze

  # search: what to look for in the settings, the only type with a search (see AuditLogs::Search).
  def initialize(account, **search)
    @account = account
    @search = search
  end

  private

  attr_reader :account

  def scoped(model)
    model.where(account_id: account.id)
  end

  def source(name, scope, **, &)
    ActivityLog::Source.new(name, scope, **, &)
  end

  def row(kind, actor, data = {})
    { kind: kind, actor: actor, data: data.compact }
  end

  def person(user)
    ActivityLog::Actor.person(user)
  end

  # Who did it: the person, or the automation when nobody signed it.
  def person_or_automation(user, name = nil)
    person(user) || ActivityLog::Actor.automation(name)
  end

  def ai(agent = nil)
    ActivityLog::Actor.ai(agent)
  end

  def conversation_data(conversation)
    return {} if conversation.nil?

    { conversation_id: conversation.display_id, contact_name: conversation.contact&.name.presence, inbox_name: conversation.inbox&.name }
  end
end
