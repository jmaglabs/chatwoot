# The daily reading of the Curador (Crm::Ai::SelfLearning) in batches: how many
# conversations one call reads (the batch, without passing the daily limit;
# nil reads them all), where the next one starts and whether the run has more
# (Crm::Ai::DailyReadingJob queues the next batch while more? is true).
module Crm::Ai::SelfLearningBatch
  LAST_TRIED = 'last_tried'.freeze

  # After a batch: whether conversations of this run are still to be read.
  def more?
    @more
  end

  private

  # What the one limit still lets this run read, before this batch
  # (Crm::Ai::DailyLimit); nil: every conversation of the day.
  def left
    return @left if defined?(@left)

    @left = Crm::Ai::DailyLimit.new(@account, run: @run).left
  end

  # How many this call reads: the batch, without passing the limit; nil reads them all.
  def take
    [@batch, left].compact.min
  end

  # A full batch means there may be more: the next batch (or, at the daily
  # limit, the next day) starts after the last one the AI answered.
  def next_cursor(cursor)
    return cursor if cursor < @now
    return resume_at(@now) if take.nil? || candidates.size < take

    @more = batch_with_room? && !stuck?
    @stopped = 'daily_limit' if limit_cuts?
    @more ? after_last_tried : resume_at(candidates.last.updated_at)
  end

  def after_last_tried
    @run.details[LAST_TRIED] = candidates.last.id
    candidates.last.updated_at
  end

  # The next batch starts at the time of the last conversation of this one (others may have the same
  # time), but does not try again the ones this run already tried there, such as one that failed.
  def not_tried(scope)
    last = @run&.details.to_h[LAST_TRIED]
    last ? scope.where('conversations.updated_at > ? OR conversations.id > ?', since, last) : scope
  end

  # Where the next run starts: this time, or the first of the last ones the AI did not answer.
  def resume_at(time)
    streak.since ? streak.since - 1.second : time
  end

  # A whole batch was read and the daily limit (if any) leaves room for more.
  def batch_with_room?
    return false unless @batch.present? && take == @batch

    left.nil? || left > take
  end

  # The limit the administrator chose left conversations of the day out: the card says so.
  def limit_cuts?
    left.present? && left <= take && candidate_scope.where.not(id: candidates.map(&:id)).exists?
  end

  # A batch that could not read any conversation (errors) and would start
  # from the same point again stops the run instead of trying them forever.
  def stuck?
    @remembered.to_i.zero? && candidates.last.updated_at <= since
  end
end
