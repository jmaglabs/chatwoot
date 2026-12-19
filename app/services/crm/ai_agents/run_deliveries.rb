# What happened to the answer of each run, read from the outbound queue and
# from the message the channel got, in one query for a whole page of runs.
#
#   RunDeliveries.new(runs).for(run) # => { status:, reason:, ... } or nil
#
# status: queued, sent, partial (some bubbles were lost; the others arrived or
# still wait in the queue) or not_sent.
class Crm::AiAgents::RunDeliveries
  def initialize(runs)
    @rows = load(runs)
  end

  def for(run)
    rows = @rows[[run.outbound_source, run.source_id]]
    return if rows.blank?

    queued = rows.select(&:queued?)
    return finished(rows) if queued.empty?

    lost = finished(rows - queued)
    return { **lost, status: 'partial' } if to_solve?(lost)

    { status: 'queued', scheduled_at: queued.map(&:scheduled_at).min }
  end

  # Whether the administrator has something to look at in this run.
  def failed?(run)
    return true if run.current_problem

    to_solve?(self.for(run))
  end

  private

  # Something was lost and it was not for an expected reason (CrmAiRun::UNDELIVERED_SQL).
  def to_solve?(delivery)
    delivery.present? && %w[partial not_sent].include?(delivery[:status]) && CrmAiRun::EXPECTED_SKIPS.exclude?(delivery[:reason])
  end

  def load(runs)
    runs = runs.select(&:outbound_source)
    return {} if runs.empty?

    CrmOutboundMessage.where(conversation_id: runs.map(&:conversation_id), source_type: runs.map(&:outbound_source).uniq,
                             source_id: runs.map(&:source_id))
                      .includes(:message).order(:id).group_by { |row| [row.source_type, row.source_id] }
  end

  def finished(rows)
    lost = rows.reject { |row| row.sent? && !refused?(row) }
    return { status: 'sent', sent_at: rows.filter_map(&:sent_at).max } if lost.empty?

    { status: lost.size < rows.size ? 'partial' : 'not_sent', **why(lost) }
  end

  # The channel (WhatsApp, for example) refused the message after it went out.
  def refused?(row)
    row.sent? && row.message&.failed?
  end

  # A cancelled bubble has no code: only a person taking over cancels it.
  def why(lost)
    refused = lost.find { |row| refused?(row) }
    return { reason: Crm::SupportCases::CHANNEL_REJECTED, channel_error: refused.message.external_error }.compact if refused

    codes = lost.filter_map(&:error_code)
    { reason: (codes - CrmAiRun::EXPECTED_SKIPS).first || codes.first || Crm::AiAgents::HUMAN_TOOK_OVER }
  end
end
