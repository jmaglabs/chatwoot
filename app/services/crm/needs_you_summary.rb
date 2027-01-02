# What waits for a person on "Precisa de você": the number of the menu and of
# the tab "Para decidir". Each part follows the permission of its own list, so
# someone who only attends counts the conversations and someone who only manages
# the AI counts the decisions. Each part also asks for its system (AccountSystems):
# the conversations and the actions to approve are of the Chat, the comments and
# the reviews of the social media; the Equipe de IA, the Cérebro and the AI
# spending are of every system. The total counts a conversation once, even when
# it asks for help and also has an action to approve or a proposal of the AI.
class Crm::NeedsYouSummary
  AI_TEAM_PERMISSIONS = %w[attendance_view report_manage contact_edit].freeze

  def initialize(account_user)
    @account_user = account_user
    @account = account_user.account
    @user = account_user.user
  end

  def counts
    decisions = { approvals: approvals.size, team: proposals.size, comments: comments, reviews: reviews, knowledge: knowledge }
    { guidance: guidance.size, budget: budget, **decisions, decide: decisions.values.sum, total: total }
  end

  private

  def total
    conversations = guidance | approvals | proposals.compact
    conversations.size + proposals.count(nil) + comments + reviews + knowledge + budget
  end

  # Conversations of the tab "Aguardando orientação".
  def guidance
    @guidance ||= if chat? && allowed?('attendance_view')
                    Crm::Attendance.new(account: @account, user: @user, administrator: @account_user.administrator?)
                                   .conversations('guidance').pluck(:id)
                  else
                    []
                  end
  end

  # The conversation of each action waiting to be approved.
  def approvals
    @approvals ||= chat? && manages_ai? ? CrmAiActionApproval.where(account_id: @account.id).waiting.pluck(:conversation_id) : []
  end

  # The conversation of each proposal of the Equipe de IA the person reaches (nil: not about one).
  def proposals
    @proposals ||= if module?(:ai_agents) && AI_TEAM_PERMISSIONS.any? { |permission| allowed?(permission) }
                     rows = CrmAiTeamActivity.where(account_id: @account.id).proposed.within_reach_of(@account_user)
                     rows = rows.where(user_id: @user.id) unless @account_user.administrator?
                     rows.pluck(:conversation_id)
                   else
                     []
                   end
  end

  # Comments with a suggestion to approve or left to the team, in the inboxes of the person.
  def comments
    @comments ||= social? ? waiting_comments.count : 0
  end

  def waiting_comments
    inboxes = SocialInboxes.of(@user.assigned_inboxes, @account)
    kept = InstagramComment.kept.where(inbox_id: inboxes.select(:id))
    kept.where(id: kept.needs_person.select(:id))
        .or(kept.where(id: InstagramCommentAutomationRun.to_approve.select(:instagram_comment_id)))
  end

  def social?
    social_desk? && (module?(:channel_facebook) || module?(:channel_instagram))
  end

  def reviews
    @reviews ||= if social_desk? && GoogleBusinessProfile.reachable.exists?(account_id: @account.id)
                   GoogleBusinessReview.shown.where(account_id: @account.id).awaiting_reply.count
                 else
                   0
                 end
  end

  # What the person may review of what the Curador found (see CrmKnowledgeSuggestion.within_reach_of).
  def knowledge
    @knowledge ||= manages_ai? ? CrmKnowledgeSuggestion.where(account_id: @account.id).within_reach_of(@account_user).pending.count : 0
  end

  # The monthly limit of AI spending is near or was reached (administrators).
  def budget
    @budget ||= if @account_user.administrator? && module?(:ai_agents)
                  CrmAiBudgetAlert.where(account_id: @account.id).alerts(Crm::Ai::Budget.current_month(@account)).count
                else
                  0
                end
  end

  def manages_ai?
    module?(:ai_agents) && allowed?('ai_agent_manage')
  end

  def chat?
    @account_user.system?(AccountSystems::CHAT)
  end

  # Who answers the comments and the reviews: the people of the social media who attend.
  def social_desk?
    @account_user.system?(AccountSystems::SOCIAL) && allowed?('attendance_view')
  end

  def allowed?(permission)
    @account_user.allowed?(permission)
  end

  def module?(name)
    AccountModules.enabled?(@account, name)
  end
end
