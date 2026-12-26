# One analysis of many conversations (Crm::Ai::PendingAnalysis) that an
# administrator started on Equipe de IA > Curador > Analisar período (or with
# conversations picked in the list), shown there with its progress and in Uso
# da IA > Em segundo plano (kind 'pending_analysis'). One at a time per
# account. The run row is saved as running when queued; each conversation to
# read gets queued_run_id, and the job (Crm::Ai::PendingAnalysisJob) reads them
# a few at a time until none is left, the administrator cancels, or the AI is
# blocked (AI off, monthly limit).
#   details: total (queued), analysed, failed, cancelled (1 when cancelled),
#            cap_cents (when it has a ceiling: the job stops there).
# A reading of the Curador can do this work too (Crm::Ai::ReadingPlan): its conversations
# wait for it (queued_run_id), and when it ends take_over! starts a run for the ones it
# could not do in its own calls.
#
#   run = Crm::Ai::PendingAnalysisRun.start!(account, ids, choice: provider, user: admin)
#   Crm::Ai::PendingAnalysisRun.current(account)   # the running run, or nil
#   Crm::Ai::PendingAnalysisRun.cancel!(run)
class Crm::Ai::PendingAnalysisRun
  KIND = 'pending_analysis'.freeze

  class << self
    def current(account)
      CrmAiBackgroundRun.where(account_id: account.id, kind: KIND, status: 'running')
                        .where(started_at: CrmAiBackgroundRun::STALE_AFTER.ago..).order(id: :desc).first
    end

    # The running run, else the last one of the past day (to show how it ended).
    def latest(account)
      current(account) || CrmAiBackgroundRun.where(account_id: account.id, kind: KIND, started_at: 1.day.ago..).order(id: :desc).first
    end

    # A run going on, or a reading that does this work too.
    def busy?(account)
      current(account).present? || Crm::Ai::SelfLearningRequest.running(account).exists?(["details ? 'pending'"])
    end

    # nil when a run is already going: the account row is locked, so two
    # clicks at the same time never start two runs.
    def start!(account, conversation_ids, choice:, user:, cap_cents: nil)
      run = account.with_lock do
        next if busy?(account)

        create_run(account, conversation_ids.size, cap_cents).tap { |created| queue(account, created, conversation_ids) }
      end
      Crm::Ai::PendingAnalysisJob.perform_later(run.id, choice.provider, choice.model, user&.id) if run
      run
    end

    # When a reading that does this work too ends: what it left goes on here, with
    # what is left of its ceiling. Not after a reading that stopped before the end: then
    # what is still queued stays as it was.
    def take_over!(reading)
      return if reading.details['pending'].blank?

      rows = CrmAiConversationAnalysis.where(queued_run_id: reading.id)
      run = create_run(reading.account, rows.count, cap_left(reading)) if rows.exists? && goes_on?(reading)
      rows.update_all(queued_run_id: run&.id) # rubocop:disable Rails/SkipsModelValidations
      return if run.nil?

      Crm::Ai::PendingAnalysisJob.set(wait: Crm::Ai::PendingAnalysisJob::PAUSE)
                                 .perform_later(run.id, *reading.details['pending'].values_at('provider', 'model'), reading.details['user_id'])
    end

    def cancel!(run)
      CrmAiBackgroundRun.transaction do
        run.lock!
        next unless run.status == 'running'

        run.add_detail(:cancelled)
        stop!(run)
      end
    end

    # Ends the run: what is still queued stays as it was.
    def stop!(run, reason = nil, error: nil)
      CrmAiConversationAnalysis.where(queued_run_id: run.id).update_all(queued_run_id: nil) # rubocop:disable Rails/SkipsModelValidations
      run.skip!(reason) if reason
      run.finish!(error: error)
    end

    def payload(run)
      return if run.nil?

      cost = run.status == 'running' ? run.usages.sum(:cost_cents) : run.cost_cents
      { id: run.id, status: run.display_status, processed: run.items_processed, skip_reason: run.skip_reason,
        error_code: run.error_code, cost_cents: cost.to_f, started_at: run.started_at&.iso8601,
        finished_at: run.finished_at&.iso8601 }.merge(counters(run.details))
    end

    def counters(details)
      { total: details['total'].to_i, analysed: details['analysed'].to_i, failed: details['failed'].to_i,
        cancelled: details['cancelled'].to_i.positive? }
    end

    def queue(account, run, conversation_ids)
      now = Time.current
      conversation_ids.each_slice(1000) do |slice|
        rows = slice.map do |id|
          { account_id: account.id, conversation_id: id, queued_run_id: run.id, created_at: now, updated_at: now }
        end
        CrmAiConversationAnalysis.upsert_all(rows, unique_by: :conversation_id, update_only: [:queued_run_id]) # rubocop:disable Rails/SkipsModelValidations
      end
    end

    private

    def create_run(account, total, cap_cents)
      CrmAiBackgroundRun.create!(account: account, kind: KIND, status: 'running', started_at: Time.current,
                                 details: { 'total' => total, 'cap_cents' => cap_cents }.compact)
    end

    # The reading got to its end and there is still something to spend.
    def goes_on?(reading)
      return false if reading.details['stopped'].present? || current(reading.account)

      (reading.status == 'ok' || reading.skip_reason == 'nothing_new') && (cap_left(reading).nil? || cap_left(reading).positive?)
    end

    # nil: it had no ceiling (the price of the model is not known).
    def cap_left(reading)
      cap = reading.details['cap_cents'].to_f
      cap - reading.cost_cents.to_f if cap.positive?
    end
  end
end
