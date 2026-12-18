# "Ligação #N": the number of a call, unique in the account across WhatsApp, phone and video. The ids repeat
# between the three tables, so they are never shown.
#
# The database gives it, as it does with the number of the conversation: a trigger takes the next value of the
# account's sequence, so calls created at the same time get different numbers.
module NumberedCall
  extend ActiveSupport::Concern

  included do
    after_create :load_display_id

    trigger.before(:insert).for_each(:row) do
      "NEW.display_id := nextval('call_dpid_seq_' || NEW.account_id);"
    end
  end

  private

  def load_display_id
    self.display_id = self.class.where(id: id).pick(:display_id)
    clear_attribute_changes([:display_id])
  end
end
