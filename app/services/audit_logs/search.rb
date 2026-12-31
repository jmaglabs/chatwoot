# The audits of an account, with the filters of the screens that list them. What the owner of the platform did to the
# account in Super Admin is kept, but is not of the account: it is never listed.
#   types:             types of the record, or Other for the ones without a filter of their own
#   query:             text in the author, in the type, in the action or in what changed (3 letters or more)
#   deletions:         only what was deleted
#   since, until_time: unix times, both or none
class AuditLogs::Search
  SUPPORTED_TYPES = %w[User AccountUser Team TeamMember InboxMember Account Inbox Webhook AutomationRule Macro Conversation Message Contact
                       AgentBot CrmAiAgentInbox CrmAiRouterInbox CrmAiSetting CrmAiProviderKey CrmAiMcpAccess CrmGoal
                       CrmChatbot CrmChatbotInbox CrmAiTool CustomRole Label CannedResponse CrmFunnel CrmAiAgent CrmKnowledgeItem
                       CrmCampaign SocialPublication Portal Integrations::Hook].freeze
  # One choice of the screen for the types of the same subject. User: entradas antigas do super admin ficaram com o
  # nome da classe STI.
  TYPE_ALIASES = {
    'User' => %w[User SuperAdmin],
    'Contact' => %w[Contact Company Note CrmContactMemory CrmContactOwner],
    'CrmFunnel' => %w[CrmFunnel CrmFunnelStage CrmFunnelMember CrmFunnelInbox CrmTask],
    'CrmAiAgent' => %w[CrmAiAgent CrmAiRouter CrmAiTeamAgent CrmAiTeamSchedule CrmAiAuditSetting CrmAiAuditCriterion
                       InstagramCommentAgent],
    'CrmAiProviderKey' => %w[CrmAiProviderKey CrmAiVoiceKey CrmAiWebSearchKey],
    'CrmKnowledgeItem' => %w[CrmKnowledgeItem CrmKnowledgeFile CrmCompanyMemory],
    'CrmCampaign' => %w[CrmCampaign Campaign CrmFollowupFlow CrmSendSetting],
    'SocialPublication' => %w[SocialPublication SocialStoryRule SocialMediaFile SocialMediaCollection InstagramCommentAutomation
                              InstagramComment],
    'Portal' => %w[Portal Category Folder Article],
    'Integrations::Hook' => %w[Integrations::Hook DashboardApp CrmMetaConnection CrmGoogleConnection GoogleBusinessConnection
                               GoogleBusinessProfile]
  }.freeze
  DELETIONS = %w[destroy merge anonymize template_destroy].freeze
  OTHER_TYPE = 'Other'.freeze
  MIN_QUERY = 3

  def initialize(account, query: nil, types: nil, deletions: false, **period)
    @account = account
    @query = query.to_s.strip
    @types = Array(types).map(&:to_s) & [*SUPPORTED_TYPES, OTHER_TYPE]
    @since = period[:since].to_i
    @until_time = period[:until_time].to_i
    @deletions = deletions
  end

  def audits
    audits = Audited::Audit.where(associated_type: 'Account', associated_id: @account.id).where.not(id: of_the_platform)
    audits = audits.where(action: DELETIONS) if @deletions
    by_text(by_period(by_type(audits)))
  end

  private

  # Super Admin signs nothing when it creates or changes the account and its people, except the modules, which have its
  # name in the changes.
  def of_the_platform
    audits = Audited::Audit.unscoped.where(associated_type: 'Account', associated_id: @account.id)
    audits.where(user_id: nil, auditable_type: %w[Account AccountUser], action: %w[create update destroy])
          .or(audits.where("audited_changes -> 'super_admin' IS NOT NULL")).select(:id)
  end

  def by_type(audits)
    return audits if @types.empty?

    scope = audits.where(auditable_type: stored_types(@types - [OTHER_TYPE]))
    return scope unless @types.include?(OTHER_TYPE)

    scope.or(audits.where.not(auditable_type: stored_types(SUPPORTED_TYPES)))
  end

  def stored_types(types)
    types.flat_map { |type| TYPE_ALIASES.fetch(type, [type]) }
  end

  def by_period(audits)
    return audits unless @since.positive? && @until_time.positive?

    audits.where(created_at: Time.zone.at(@since)..Time.zone.at(@until_time))
  end

  def by_text(audits)
    return audits if @query.length < MIN_QUERY

    like = "%#{ActiveRecord::Base.sanitize_sql_like(@query)}%"
    audits.joins("LEFT JOIN users ON users.id = audits.user_id AND audits.user_type = 'User'")
          .where('users.name ILIKE :like OR users.email ILIKE :like OR audits.auditable_type ILIKE :like ' \
                 'OR audits.action ILIKE :like OR audits.audited_changes::text ILIKE :like', like: like)
  end
end
