# Who answers a conversation with its assignee, and what happens to them when the assignee or the status
# changes, whatever changed it: panel, list, bulk action, macro, API, automation or the AI.
module AttendanceHandler
  extend ActiveSupport::Concern

  included do
    has_many :conversation_co_assignees, dependent: :delete_all
    has_many :co_assignees, through: :conversation_co_assignees, source: :user
    has_many :attendance_notices, class_name: 'ConversationAttendanceNotice', dependent: :delete_all
    has_many :open_invites, -> { open_invites }, class_name: 'ConversationAttendanceNotice', dependent: nil, inverse_of: :conversation
    has_many :invited_people, through: :open_invites, source: :user

    after_save :pass_attendance_on, :pass_ai_alerts, if: :saved_change_to_assignee_id?
    after_save :cancel_invites, if: :attendance_over?
    # The private note written with a transfer (Crm::AttendanceHandover), shown in the window of who gets it.
    attr_accessor :transfer_note
  end

  # "Só o atribuído responde": a resolved conversation of a colleague that an agent reopens goes to them,
  # whatever reopened it (button, bulk action or macro). Guests and administrators leave it as it is.
  def take_on_reopening
    return unless Conversations::PendingRule.person_acting? && Conversations::ReplyRule.enabled?(account)

    rule = Conversations::ReplyRule.new(conversation: self, user: Current.user)
    self.assignee = Current.user unless rule.assignee? || rule.administrator?
  end

  # Read again after the people who answer it change.
  def reset_attendance
    [:conversation_co_assignees, :co_assignees, :open_invites, :invited_people].each { |name| association(name).reset }
  end

  private

  # The new assignee leaves "Também atendem"; with nobody assigned, or when somebody else takes one already
  # resolved, nobody else answers either.
  def pass_attendance_on
    leaving = conversation_co_assignees
    leaving = leaving.where(user_id: assignee_id) if assignee_id.present? && status_before_last_save != 'resolved'
    left_ids = leaving.pluck(:user_id)
    leaving.delete_all
    @attendance_takeover = Conversations::AttendanceRecorder.new(self, left_ids: left_ids).perform
    # Who became the assignee needs no invitation any more.
    open_invites.where(user_id: assignee_id).find_each { |invite| invite.close!('cancelled') } if assignee_id.present?
    reset_attendance
  end

  # Who leaves the conversation leaves the AI alerts they took in it.
  def pass_ai_alerts
    previous = assignee_id_before_last_save
    Crm::AttendanceHandover.pass_alerts(self, from: previous, to: assignee_id) if previous
  end

  def attendance_over?
    (saved_change_to_assignee_id? && assignee_id.blank?) || (saved_change_to_status? && resolved?)
  end

  def cancel_invites
    open_invites.find_each { |invite| invite.close!('cancelled') }
    reset_attendance
  end
end
