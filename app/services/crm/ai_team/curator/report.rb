# Answer of the Curador de conhecimento in the Central de IA when a reading it
# was asked for ends: how many conversations it read, how many suggestions it
# created and why it stopped, if it did. The button of the request
# ({ type: 'learning_run', run_id: }) turns 'done'; a second call does nothing.
class Crm::AiTeam::Curator::Report
  include Crm::AiTeam::Curator::Text

  def initialize(run)
    @run = run
  end

  def deliver
    return if @run.status == 'running'

    message = request_message
    return if message.nil?

    Crm::AiTeam.in_account_language(@run.account) { answer(message) }
  end

  private

  def request_message
    CrmAiTeamMessage.where(account_id: @run.account_id)
                    .where('actions @> ?', [{ type: 'learning_run', run_id: @run.id }].to_json).order(:id).last
  end

  def answer(message)
    return unless mark_done(message)

    reply = message.thread.messages.create!(account_id: @run.account_id, role: 'assistant', agent_kind: 'curator', content: content,
                                            actions: [link_to_suggestions], status: @run.status == 'error' ? 'error' : 'ok')
    message.thread.update!(last_message_at: reply.created_at)
  end

  # false when the answer was already given (a retried job).
  def mark_done(message)
    message.with_lock do
      pending = Array(message.actions).none? { |action| action['run_id'] == @run.id && action['state'] == 'done' }
      message.update!(actions: message.actions.map { |action| action['run_id'] == @run.id ? action.merge('state' => 'done') : action }) if pending
      pending
    end
  end

  def content
    lines = [headline]
    lines << t("stopped.#{stopped}", cap: money(@run.details['cap_cents'])) if stopped
    lines << t('cost', amount: money(@run.cost_cents)) if @run.cost_cents.to_f.positive?
    lines << t('only_suggests')
    lines.join("\n\n")
  end

  def headline
    return t("report.#{refused}") if @run.status == 'error' && refused
    return t('report.error', read: count_text(:read, @run.items_processed)) if @run.status == 'error'
    return t("report.skipped.#{skip_key}") if @run.status == 'skipped'

    t('report.done', read: count_text(:read, @run.items_processed), created: count_text(:created, @run.items_created))
  end

  def count_text(key, count)
    t("counts.#{key}", count: count)
  end

  # The provider refused the key ('unauthorized') or has no credit ('payment_required'), or no AI answered ('no_answer'); nil.
  def refused
    @run.stopped_code if CrmAiBackgroundRun::FAILED.include?(@run.stopped_code)
  end

  def headline_says_why?
    @run.status == 'skipped' || (@run.status == 'error' && refused.present?)
  end

  # Why the reading stopped before the end: 'budget', 'cost_cap', 'off', 'cancelled', 'blocked' or a refusal.
  def stopped
    return if headline_says_why?

    details = @run.details.to_h
    return unless details['stopped']

    refused || %w[budget cost_cap off cancelled].find { |code| code == @run.stopped_code } || 'blocked'
  end

  def skip_key
    case @run.skip_reason
    when 'over_budget', 'blocked_budget' then 'budget'
    when 'off', 'cost_cap', 'cancelled' then @run.skip_reason
    when 'nothing_new' then 'nothing_new'
    else 'blocked'
    end
  end
end
