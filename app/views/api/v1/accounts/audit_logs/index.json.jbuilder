json.audit_logs(@audit_logs.map { |audit| AuditLogs::Presenter.new(audit).payload })
json.current_page @current_page
json.per_page @per_page
json.total_entries @total_entries
