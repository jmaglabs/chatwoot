# A bulk action running in the background: the frozen items, how far it got and what
# could not be done. Kept in Redis for a day, only to show the result.
class BulkOperations::Operation
  TTL = 1.day
  LISTED_FAILURES = 50

  attr_reader :id

  def self.create!(account:, user:, selection:, action:, **values)
    operation = new(account, SecureRandom.uuid)
    operation.start(user: user, selection: selection, action: action, **values)
    operation
  end

  def self.find(account, id)
    operation = new(account, id)
    operation if operation.exists?
  end

  def initialize(account, id)
    @account = account
    @id = id
  end

  def start(user:, selection:, action:, labels: [], lead_values: {})
    attributes = { user_id: user.id, type: selection.type, action: action, labels: labels.to_json,
                   lead_values: lead_values.to_json, total: selection.count, processed: 0, succeeded: 0 }
    Redis::Alfred.with do |conn|
      conn.multi do |transaction|
        selection.item_ids.each_slice(1000) { |ids| transaction.rpush(items_key, ids) }
        transaction.hset(state_key, attributes.transform_keys(&:to_s))
        [items_key, state_key].each { |key| transaction.expire(key, TTL.to_i) }
      end
    end
  end

  def exists?
    state.present?
  end

  def state
    @state ||= Redis::Alfred.with { |conn| conn.hgetall(state_key) }
  end

  def reload
    @state = nil
    self
  end

  def user_id = state['user_id'].to_i
  def type = state['type']
  def action = state['action']
  def labels = JSON.parse(state['labels'])
  def lead_values = JSON.parse(state['lead_values'] || '{}').symbolize_keys
  def total = state['total'].to_i
  def processed = state['processed'].to_i
  def succeeded = state['succeeded'].to_i
  def finished? = processed >= total

  # The position is the number of items already done, so a job that starts again goes on from there.
  def next_ids(limit)
    Redis::Alfred.lrange(items_key, processed, processed + limit - 1).map(&:to_i)
  end

  # reason: nil when it worked.
  def record(item_id, reason)
    Redis::Alfred.with do |conn|
      conn.multi do |transaction|
        transaction.hincrby(state_key, 'processed', 1)
        transaction.hincrby(state_key, reason ? "failed:#{reason}" : 'succeeded', 1)
        if reason
          transaction.rpush(failures_key, { id: item_id, reason: reason }.to_json)
          transaction.ltrim(failures_key, 0, LISTED_FAILURES - 1)
          transaction.expire(failures_key, TTL.to_i)
        end
      end
    end
    reload
  end

  def failure_counts
    state.select { |key, _| key.start_with?('failed:') }.transform_keys { |key| key.delete_prefix('failed:') }.transform_values(&:to_i)
  end

  # The first items that failed, with the name they have now.
  def failures
    rows = Redis::Alfred.lrange(failures_key).map { |row| JSON.parse(row) }
    names = BulkOperations::Selection.scope_for(@account, type).where(id: rows.pluck('id')).pluck(:id, :name).to_h
    rows.map { |row| row.merge('name' => names[row['id']]) }
  end

  private

  def state_key = key('STATE')
  def items_key = key('ITEMS')
  def failures_key = key('FAILURES')

  def key(part)
    format(Redis::Alfred::BULK_OPERATION, account_id: @account.id, id: @id, part: part)
  end
end
