# Passes a conversation to people from the Atendimento page.
#   take!     ("Assumir") assigns it to the person, unless someone else has it
#             (or has it while the customer waits longer than the account's
#             assignee_idle_minutes: then it is taken from them, see
#             Conversations::IdleTakeover).
#   transfer! ("Transferir") passes it to another agent or to a team (the team
#             then sees it in the queue, or Chatwoot assigns someone of the
#             team when it auto-assigns, never the person transferring), with
#             an optional private note.
# Both open the conversation and pause the CRM AI in it, as a human reply
# does: it stays with people until someone gives it back to the AI. Nothing is
# sent to the customer (the note is private).
#
# Whoever leaves the conversation leaves its AI alerts too (pass_alerts, also
# called by Conversation whenever the assignee changes): it goes from their
# Minhas to who has it now, or back to the Fila until someone takes it.
class Crm::AttendanceHandover
  MAX_NOTE = 1_000

  class Error < StandardError
    attr_reader :key

    def initialize(key)
      @key = key
      super(I18n.t("crm_attendance.errors.#{key}"))
    end
  end

  # The alerts stay attended (the AI stays quiet); only who answers for them
  # changes. updated_at stays: it says since when the pause waits for a person
  # (Crm::AiAgents::AnsweredPauses).
  # rubocop:disable Rails/SkipsModelValidations
  def self.pass_alerts(conversation, from:, to: nil)
    SupportCase.acknowledged.where(conversation_id: conversation.id, acknowledged_by_id: from).update_all(acknowledged_by_id: to)
    return if to

    CrmAiHandoff.paused.where(conversation_id: conversation.id, status: 'acknowledged').update_all(acknowledged_by_id: nil)
  end
  # rubocop:enable Rails/SkipsModelValidations

  def initialize(conversation:, user:)
    @conversation = conversation
    @user = user
  end

  def take!
    @conversation.with_lock do
      previous = @conversation.assignee
      waiting_since = @conversation.waiting_since
      takeover = Conversations::ReplyRule.new(conversation: @conversation, user: @user).idle_takeover?(@user.id)
      raise Error, :already_taken if with_someone_else? && !takeover
      raise Error, :not_assignable unless assignable?(@user)

      @conversation.update!(assignee: @user, status: :open)
      CrmAiHandoff.attend!(@conversation, @user)
      Conversations::IdleTakeover.new(conversation: @conversation, user: @user, previous: previous, waiting_since: waiting_since).record if takeover
    end
  end

  def transfer!(assignee: nil, team: nil, note: nil)
    raise Error, :target_missing if assignee.nil? && team.nil?
    raise Error, :note_long if note.to_s.strip.length > MAX_NOTE

    @conversation.with_lock do
      raise Error, :not_assignable if assignee && !assignable?(assignee)

      @conversation.update!(assignee: assignee, team: team || @conversation.team, status: :open)
      give_back_to_team(assignee)
      CrmAiHandoff.attend!(@conversation, @user)
      self.class.pass_alerts(@conversation, from: @user.id, to: @conversation.assignee_id)
      wait_for_team
      add_note(note.to_s.strip)
    end
  end

  private

  # Who the system chose did not take it yet (Conversations::PendingRule).
  def with_someone_else?
    @conversation.assignee_id.present? && @conversation.assignee_id != @user.id &&
      !Conversations::PendingRule.waiting_to_be_taken?(@conversation)
  end

  # A team with auto-assignment picks someone of the team (Chatwoot's
  # AssignmentHandler); it must not be the person passing the conversation on.
  def give_back_to_team(assignee)
    @conversation.update!(assignee: nil) if assignee.nil? && @conversation.assignee_id == @user.id
  end

  def assignable?(user)
    @conversation.inbox.assignable_agents.include?(user)
  end

  # Someone of the team still has to pick it up: what was said before the
  # transfer does not take it out of the queue (Crm::AiAgents::AnsweredPauses).
  def wait_for_team
    return if @conversation.assignee_id.present?

    CrmAiHandoff.paused.where(conversation_id: @conversation.id).find_each(&:touch)
  end

  def add_note(note)
    return if note.blank?

    Messages::MessageBuilder.new(@user, @conversation, { content: note, private: true, message_type: :outgoing }).perform
  end
end
