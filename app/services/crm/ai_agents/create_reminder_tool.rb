# Tool the model calls to remind the person who receives the handoffs to come
# back to this conversation. It only acknowledges; Crm::AiAgents::Actions checks
# the date and creates the reminder after the answer is accounted.
class Crm::AiAgents::CreateReminderTool < RubyLLM::Tool
  description 'Create a reminder for the team member listed under "Reminders" to come back to this conversation at a given date ' \
              'and time, for example when the customer asks to be called later. Then keep answering the customer normally.'
  parameter :remind_at, description: 'Local date and time of the reminder, as YYYY-MM-DD HH:MM, in the time zone of "Now"'
  parameter :note, description: 'What the person should do, in one short sentence'

  def self.tool_name
    'create_reminder'
  end

  def execute(remind_at:, note:)
    { status: 'accepted', remind_at: remind_at.to_s, note: note.to_s }
  end
end
