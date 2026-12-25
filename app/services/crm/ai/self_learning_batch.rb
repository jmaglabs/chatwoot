# The daily reading of the Curador (Crm::Ai::SelfLearning) in batches: how many
# conversations one call reads (the batch, without passing the daily limit;
# nil reads them all), where the next one starts and whether the run has more
# (Crm::Ai::DailyReadingJob queues the next batch while more? is true).
module Crm::Ai::SelfLearningBatch
  # After a batch: whether conversations of this run are still to be read.
  def more?
    @more
  end

  private

  # nil: every conversation of the day ("Todas as conversas do dia").
  def daily_limit
    settings.learning_daily_limit
  end

  # How many this call reads: the batch, without passing the daily limit
  # (what the run already read counts); nil reads them all.
  def take
    return @take if defined?(@take)

    left = daily_limit && (daily_limit - @run&.items_processed.to_i)
    @take = [@batch, left].compact.min
  end

  # A full batch means there may be more: the next batch (or, at the daily
  # limit, the next day) starts after the last one.
  def next_cursor(cursor)
    return cursor if cursor < @now
    return @now if take.nil? || candidates.size < take

    @more = batch_with_room? && !stuck?
    @stopped = 'daily_limit' if limit_cuts?
    candidates.last.updated_at
  end

  # A whole batch was read and the daily limit (if any) leaves room for more.
  def batch_with_room?
    return false unless @batch.present? && take == @batch

    daily_limit.nil? || daily_limit - @run&.items_processed.to_i > take
  end

  # The limit the administrator chose left conversations of the day out: the card says so.
  def limit_cuts?
    daily_limit.present? && daily_limit - @run&.items_processed.to_i <= take &&
      candidate_scope.where.not(id: candidates.map(&:id)).exists?
  end

  # A batch that could not read any conversation (errors) and would start
  # from the same point again stops the run instead of trying them forever.
  def stuck?
    @remembered.to_i.zero? && candidates.last.updated_at <= since
  end
end
