# Cadastros e configurações: the audit log (who entered, and what was created, changed or deleted).
# The screen writes the line from the audit, as it does in every place that shows one (helper/auditlogHelper.js).
class ActivityLog::Sources::Settings < ActivityLog::Sources::Base
  # An outside AI that used the account through its access (MCP).
  OUTSIDE_AI = 'mcp_call'.freeze

  def all
    [audits]
  end

  private

  def audits
    authors = {
      people: ->(scope, id) { id ? scope.where(user_type: 'User', user_id: id) : scope.where.not(user_id: nil) },
      ai: ->(scope, id) { id ? scope.none : scope.where(user_id: nil, action: OUTSIDE_AI) },
      automation: ->(scope, _id) { scope.where(user_id: nil).where.not(action: OUTSIDE_AI) }
    }
    names = AuditLogs::Names.new(account.id)
    source('audit', AuditLogs::Search.new(account, **@search).audits, who: authors, includes: [:auditable, :user]) do |audit|
      presenter = AuditLogs::Presenter.new(audit, names)
      row('audit', actor(audit, presenter.user_name), audit: presenter.payload)
    end
  end

  # Always the person, also who runs the platform: here they are someone of the account.
  def actor(audit, name)
    return ActivityLog::Actor.new(type: 'person', id: audit.user_id, name: name) if audit.user_id

    audit.action == OUTSIDE_AI ? ai : ActivityLog::Actor.automation
  end
end
