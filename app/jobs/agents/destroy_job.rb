class Agents::DestroyJob < ApplicationJob
  queue_as :low

  def perform(account, user)
    ActiveRecord::Base.transaction do
      destroy_notification_setting(account, user)
      remove_user_from_teams(account, user)
      remove_user_from_inboxes(account, user)
      Crm::AttendanceHandover.left_account(account, user)
      remove_co_assignees(account, user)
      remove_attendance_notices(account, user)
      unassign_conversations(account, user)
      remove_user_from_crm_funnels(account, user)
    end
  end

  private

  def remove_user_from_inboxes(account, user)
    inboxes = account.inboxes.all
    inbox_members = user.inbox_members.where(inbox_id: inboxes.pluck(:id))
    inbox_members.destroy_all
  end

  def remove_user_from_teams(account, user)
    teams = account.teams.all
    team_members = user.team_members.where(team_id: teams.pluck(:id))
    team_members.destroy_all
  end

  def destroy_notification_setting(account, user)
    # Removed and added back before this job ran: the new membership owns the setting.
    return if AccountUser.exists?(account_id: account.id, user_id: user.id)

    setting = user.notification_settings.find_by(account_id: account.id)
    setting&.destroy!
  end

  def remove_user_from_crm_funnels(account, user)
    CrmFunnelMember.where(account_id: account.id, user_id: user.id).delete_all
    CrmFunnel.where(account_id: account.id, last_assigned_user_id: user.id).update_all(last_assigned_user_id: nil) # rubocop:disable Rails/SkipsModelValidations
    CrmTask.where(account_id: account.id, assignee_id: user.id).update_all(assignee_id: nil) # rubocop:disable Rails/SkipsModelValidations
  end

  # The person answers nothing here any more, and nobody else answers a
  # conversation left with nobody assigned (as AttendanceHandler does).
  def remove_co_assignees(account, user)
    answering = ConversationCoAssignee.where(account_id: account.id)
    left = account.conversations.where(assignee_id: user.id).select(:id)
    answering.where(user_id: user.id).or(answering.where(conversation_id: left)).delete_all
  end

  # Nobody is invited any more to a conversation left with nobody assigned.
  def remove_attendance_notices(account, user)
    notices = ConversationAttendanceNotice.where(account_id: account.id)
    left = account.conversations.where(assignee_id: user.id).select(:id)
    notices.open_invites.where(conversation_id: left).where.not(user_id: user.id).find_each { |invite| invite.close!('cancelled') }
    notices.where(user_id: user.id).delete_all
  end

  def unassign_conversations(account, user)
    # rubocop:disable Rails/SkipsModelValidations
    unassigned_count = user.assigned_conversations.where(account: account).in_batches.update_all(assignee_id: nil)
    # rubocop:enable Rails/SkipsModelValidations

    return unless unassigned_count.positive?

    ::Conversations::UnreadCounts::FilteredCountInvalidator.new(account).conversation_changed!
  end
end
