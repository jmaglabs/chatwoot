# Auditoria da IA > Conversas: rates the conversations an administrator picked
# (see Crm::Ai::AuditConversations#targets), day by day, in one run shown in
# Uso da IA > Execuções > Em segundo plano. The run row is saved when queued.
# Uses the daily audit (Crm::Ai::DailyAudit with only:), so the AI switch, the
# monthly limit and the criteria apply, and what was rated meanwhile is not
# rated twice.
#
#   Crm::Ai::AuditConversationsJob.perform_later(account.id, run.id, [[12, '2026-12-19'], [15, '2026-12-20']])
class Crm::Ai::AuditConversationsJob < ApplicationJob
  queue_as :low

  def perform(account_id, run_id, targets)
    run = CrmAiBackgroundRun.find_by(id: run_id, account_id: account_id, status: 'running')
    return if run.nil?
    return skip(run) unless AccountModules.enabled?(run.account, 'ai_agents')

    run.update!(started_at: Time.current)
    CrmAiBackgroundRun.track(account: run.account, kind: run.kind, run: run) { |current| audit(run.account, current, targets) }
  end

  private

  def skip(run)
    run.skip!('off')
    run.finish!
  end

  def audit(account, run, targets)
    targets.group_by(&:last).sort.each do |day, list|
      audit = Crm::Ai::DailyAudit.new(account, date: Date.iso8601(day), only: list.map(&:first))
      audit.perform(run: run)
      break if audit.stopped?
    end
  end
end
