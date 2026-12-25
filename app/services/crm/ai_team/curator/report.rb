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
    lines << t("stopped.#{stopped}", max: CrmKnowledgeSuggestion::MAX_PENDING) if stopped
    lines << t('cost', amount: money(@run.cost_cents)) if @run.cost_cents.to_f.positive?
    lines << t('only_suggests')
    lines.join("\n\n")
  end

  def headline
    return t('report.error', read: count_text(:read, @run.items_processed)) if @run.status == 'error'
    return t("report.skipped.#{skip_key}") if @run.status == 'skipped'

    t('report.done', read: count_text(:read, @run.items_processed), created: count_text(:created, @run.items_created))
  end

  def count_text(key, count)
    t("counts.#{key}", count: count)
  end

  # Why the reading stopped before the end: 'queue_full', 'budget' or 'blocked'.
  def stopped
    return if @run.status == 'skipped'

    details = @run.details.to_h
    return unless details['stopped']
    return 'queue_full' if details['stopped_queue_full']

    details['stopped_over_budget'] ? 'budget' : 'blocked'
  end

  def skip_key
    case @run.skip_reason
    when 'queue_full' then 'queue_full'
    when 'over_budget', 'blocked_budget' then 'budget'
    when 'off' then 'off'
    when 'nothing_new' then 'nothing_new'
    else 'blocked'
    end
  end
end
