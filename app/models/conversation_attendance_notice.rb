# == Schema Information
#
# Table name: conversation_attendance_notices
#
#  id              :bigint           not null, primary key
#  closed_at       :datetime
#  kind            :string           not null
#  outcome         :string
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#  actor_id        :bigint
#  conversation_id :bigint           not null
#  note_message_id :bigint
#  user_id         :bigint           not null
#
# Indexes
#
#  index_attendance_notices_open_by_person                   (account_id,user_id) WHERE (closed_at IS NULL)
#  index_attendance_notices_open_invites                     (conversation_id,user_id) UNIQUE WHERE ((kind = 'invite') AND (closed_at IS NULL))
#  index_conversation_attendance_notices_on_actor_id         (actor_id)
#  index_conversation_attendance_notices_on_conversation_id  (conversation_id)
#  index_conversation_attendance_notices_on_user_id          (user_id)
#

# What a person of the team is told, in a window of the dashboard, about who answers a conversation. It
# stays open (closed_at blank) until the person reads it, so who was away sees it later.
#   invite           someone asks them to answer it together: it waits for "Aceitar" or "Recusar"
#                    (Conversations::Invitations), with the outcome accepted, refused or cancelled
#   invite_accepted, invite_refused   what the person they invited answered
#   transferred      the conversation was passed to them
#   moved            the conversation they answered was passed to someone else, by another person
#   taken_over       somebody took over their conversation; they go on answering it together
#   guest_left       a person who answered with them left
#   guest_removed    they no longer answer it together
# Written by Conversations::AttendanceRecorder and Conversations::Invitations. What was typed for the
# person is a private note of the conversation (note_message), never copied here.
class ConversationAttendanceNotice < ApplicationRecord
  KINDS = %w[invite invite_accepted invite_refused transferred moved taken_over guest_left guest_removed].freeze
  OUTCOMES = %w[accepted refused cancelled].freeze
  EVENT = 'attendance_notice.changed'.freeze
  # The ones that also go to the bell, by e-mail and push. "transferred" already goes, as an assignment.
  NOTIFICATIONS = { 'invite' => 'conversation_invite', 'taken_over' => 'conversation_taken_over' }.freeze

  # What the person does in the conversation now: only the latest one counts.
  OWN_PART = %w[transferred moved taken_over guest_removed].freeze

  belongs_to :account
  belongs_to :conversation
  belongs_to :user
  belongs_to :actor, class_name: 'User', optional: true
  belongs_to :note_message, class_name: 'Message', optional: true

  validates :kind, inclusion: { in: KINDS }
  validates :outcome, inclusion: { in: OUTCOMES }, allow_nil: true

  before_validation -> { self.account_id = conversation&.account_id }, on: :create
  before_create :close_outdated, if: -> { OWN_PART.include?(kind) }
  after_create_commit :notify_person
  after_commit :refresh_screen, on: [:create, :update]

  scope :standing, -> { where(closed_at: nil) }
  scope :open_invites, -> { standing.where(kind: 'invite') }

  def invite?
    kind == 'invite'
  end

  def close!(outcome = nil)
    update!(closed_at: Time.current, outcome: outcome) if closed_at.nil?
  end

  private

  def close_outdated
    # rubocop:disable Rails/SkipsModelValidations
    self.class.standing.where(conversation_id: conversation_id, user_id: user_id, kind: OWN_PART).update_all(closed_at: Time.current)
    # rubocop:enable Rails/SkipsModelValidations
  end

  def notify_person
    type = NOTIFICATIONS[kind]
    return unless type

    NotificationBuilder.new(notification_type: type, user: user, account: account, primary_actor: conversation, secondary_actor: actor).perform
  end

  # The windows of the person are read again (AttendanceNoticesController#index).
  def refresh_screen
    ActionCableBroadcastJob.perform_later([user.pubsub_token], EVENT, { id: id, account_id: account_id })
  end
end
