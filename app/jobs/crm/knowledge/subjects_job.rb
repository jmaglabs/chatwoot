# The AI files articles and facts of the company that have no subject (Cérebro). Only the subject is written:
# the text and who edited it last stay, and what a person filed is never changed.
class Crm::Knowledge::SubjectsJob < ApplicationJob
  queue_as :low

  def perform(account_id, item_ids, memory_ids)
    account = Account.find_by(id: account_id)
    Crm::Knowledge::SubjectFiler.new(account, item_ids: item_ids, memory_ids: memory_ids).perform if account
  end
end
