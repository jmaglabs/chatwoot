# Macros waiting for the customer's silence: a message or a resolved
# conversation ends the wait or starts the count again. See Macros::Runner.
class MacroRunListener < BaseListener
  def message_created(event)
    message = event.data[:message]
    return if message.private? || message.activity?

    sync(message.conversation_id)
  end

  def conversation_resolved(event)
    sync(event.data[:conversation].id)
  end

  private

  def sync(conversation_id)
    MacroRun.waiting.where(conversation_id: conversation_id).find_each { |run| Macros::Runner.new(run).sync! }
  end
end
