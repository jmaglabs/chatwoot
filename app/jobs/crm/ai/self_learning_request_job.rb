# Reads now the conversations an administrator asked the Curador de conhecimento
# for (Crm::Ai::SelfLearningRequest), the newest first, in the run saved when
# queued. A conversation that was read meanwhile and did not change is skipped,
# so a job cut short (deploy, restart) goes on where it stopped. It stops when
# the AI of the account is blocked (switch, monthly limit) or the queue of
# suggestions is full, and then answers in the Central de IA
# (Crm::AiTeam::Curator::Report).
#
#   Crm::Ai::SelfLearningRequestJob.perform_later(account.id, run.id, [981, 975])
class Crm::Ai::SelfLearningRequestJob < ApplicationJob
  queue_as :low

  def perform(account_id, run_id, ids)
    run = CrmAiBackgroundRun.find_by(id: run_id, account_id: account_id, status: 'running')
    return if run.nil?

    if AccountModules.enabled?(run.account, 'ai_agents') && CrmAiSetting.for(run.account).self_learning_enabled?
      CrmAiBackgroundRun.track(account: run.account, kind: run.kind, run: run) { |current| read(run.account, current, ids) }
    else
      run.skip!('off')
      run.finish!
    end
  ensure
    Crm::AiTeam::Curator::Report.new(run.reload).deliver if run&.persisted?
  end

  private

  def read(account, run, ids)
    learning = Crm::Ai::SelfLearning.new(account)
    targets = Crm::Ai::SelfLearningTargets.new(account)
    account.conversations.where(id: ids).reorder(last_activity_at: :desc, id: :desc).each do |conversation|
      next unless targets.include?(conversation.id)

      outcome = learning.learn(conversation, run: run)
      break stop(run, outcome.reason) if outcome.status == :stop

      count(run, outcome)
    end
  end

  # The counters are saved as it goes, so the Central shows the progress.
  def count(run, outcome)
    return run.add_detail(:skipped) if outcome.status == :skipped

    run.items_processed += 1
    run.items_created += outcome.created
    run.save!
  end

  # Why it stopped before the end (the AI is blocked or the queue is full).
  def stop(run, reason)
    run.skip!(reason.presence || 'blocked') if run.items_processed.zero?
    run.details['stopped'] = 1
    run.details["stopped_#{reason.presence || 'blocked'}"] = 1
  end
end
