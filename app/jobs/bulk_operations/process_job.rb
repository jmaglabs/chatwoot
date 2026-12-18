# Runs a bulk action item by item. Small batches give way to the other jobs and make
# a restart of the server cost little.
class BulkOperations::ProcessJob < ApplicationJob
  queue_as :medium

  BATCH_SIZE = 50

  def perform(account, operation_id)
    operation = BulkOperations::Operation.find(account, operation_id)
    return if operation.nil? || operation.finished?

    process_batch(account, operation)
    self.class.perform_later(account, operation_id) unless operation.finished?
  end

  private

  def process_batch(account, operation)
    ids = operation.next_ids(BATCH_SIZE)
    items = BulkOperations::Selection.scope_for(account, operation.type).where(id: ids).index_by(&:id)
    item_action = BulkOperations::ItemAction.new(operation)
    ids.each { |id| operation.record(id, item_action.perform(items[id])) }
  end
end
