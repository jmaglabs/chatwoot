# Configurações e acessos: the audit log (who entered, changed settings, users, teams or deleted something).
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
    source('audit', AuditLogs::Search.new(account, **@search).audits, who: authors, includes: [:auditable, :user]) do |audit|
      row('audit', actor(audit), audit: AuditLogs::Presenter.new(audit).payload)
    end
  end

  # An administrator of the platform is shown without the name.
  def actor(audit)
    return ActivityLog::Actor.new(type: 'person') if audit.user.is_a?(SuperAdmin) || (audit.user_id && audit.user.nil?)
    return person(audit.user) if audit.user

    audit.action == OUTSIDE_AI ? ai : ActivityLog::Actor.automation
  end
end
