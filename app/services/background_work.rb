# What the account has going on in the background now, for the card at the top
# of the Visão geral: the readings and analyses of the AI, the imports and the
# exports, each one with how far it got. Only records that keep their progress,
# and only what the person may see on the page of each one. A work of the AI that
# a person asked for stays for a day after it ends, with how it ended.
# Read often (the card asks again every few seconds): one light query for each
# type, with no count of conversations.
#
#   work = BackgroundWork.new(account: account, user: user, account_user: account_user)
#   work.available? # => false: nothing here for this person, do not ask again
#   work.items      # => [{ key: 'ai-12', type: 'ai', kind: 'self_learning', state: 'running', done: 673, total: 2922, ... }]
class BackgroundWork
  AI_KINDS = %w[pending_analysis self_learning daily_audit audit_on_demand instruction_coach google_review_replies comment_replies].freeze
  # Started by a person; self_learning only with the detail on_demand (else it is the daily round).
  ASKED_KINDS = %w[pending_analysis audit_on_demand google_review_replies comment_replies].freeze
  FINISHED_FOR = 1.day
  # The oldest start still read: a long reading goes on for hours, not for days.
  STARTED_WITHIN = 7.days

  def initialize(account:, user:, account_user:)
    @account = account
    @account_user = account_user
    @context = { user: user, account: account, account_user: account_user }
  end

  def available?
    ai? || imports? || exports?
  end

  def items
    ai_items + import_items + export_items
  end

  private

  def ai?
    member? && AccountModules.enabled?(@account, 'ai_agents') && CrmAiSettingPolicy.new(@context, CrmAiSetting).index?
  end

  def imports?
    member? && AccountModules.enabled?(@account, 'data_import') && DataImportPolicy.new(@context, DataImport).index?
  end

  def exports?
    member? && DataExportPolicy.new(@context, DataExport).index?
  end

  # An agent bot has no role in the account.
  def member?
    @account_user.present?
  end

  def ai_items
    return [] unless ai?

    running, ended = ai_runs.partition { |run| run.display_status == 'running' }
    (running + last_asked(ended, except: running.map(&:kind))).map { |run| ai_item(run) }
  end

  # The latest of each kind that a person asked for; one that runs again takes its place.
  def last_asked(runs, except:)
    runs.select { |run| asked?(run) && except.exclude?(run.kind) }.uniq(&:kind)
  end

  def ai_runs
    CrmAiBackgroundRun.where(account_id: @account.id, kind: AI_KINDS, started_at: STARTED_WITHIN.ago.., updated_at: FINISHED_FOR.ago..)
                      .recent_first.to_a
  end

  def asked?(run)
    ASKED_KINDS.include?(run.kind) || run.details.key?('on_demand')
  end

  def ai_item(run)
    details = run.details
    # What was read; the analysis of what is left to do counts the ones with an error apart.
    done = run.items_processed
    done = details['analysed'].to_i if run.kind == Crm::Ai::PendingAnalysisRun::KIND && run.display_status != 'running'
    { key: "ai-#{run.id}", type: 'ai', kind: run.kind, state: ai_state(run), only: details['only'], done: done,
      total: (details['total'] || details['requested'])&.to_i, failed: (details['failed'] || details['skipped']).to_i }
  end

  def ai_state(run)
    return 'running' if run.display_status == 'running'
    return 'cancelled' if run.details['cancelled'].to_i.positive?

    run.stopped_code || (run.skip_reason.present? && run.skip_reason != 'nothing_new') ? 'stopped' : 'done'
  end

  def import_items
    return [] unless imports?

    moving(DataImportPolicy::Scope.new(@context, DataImport).resolve).map do |import|
      done, total = import_progress(import)
      { key: "import-#{import.id}", type: 'import', id: import.id, name: import.name, state: 'running', done: done, total: total }
    end
  end

  # Contacts and conversations together; without the total of one of them there is no total.
  def import_progress(import)
    groups = import.stats.to_h.values_at(*import.import_types).map(&:to_h)
    totals = groups.pluck('total')
    [groups.sum { |group| (group['processed'] || group['imported']).to_i }, (totals.sum(&:to_i) if totals.any? && totals.all?)]
  end

  def export_items
    return [] unless exports?

    moving(DataExportPolicy::Scope.new(@context, DataExport).resolve).map do |export|
      { key: "export-#{export.id}", type: 'export', id: export.id, name: export.name, state: 'running',
        done: export.processed_records, total: export.total_records }
    end
  end

  # Waiting or running, and not cut short (DataImport#stalled?, the same time for an export).
  def moving(scope)
    scope.where(status: [:pending, :processing], updated_at: DataImport::IMPORT_STALLED_AFTER.ago..).order(id: :desc)
  end
end
