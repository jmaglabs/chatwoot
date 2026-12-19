# The follow-ups in progress of an account, soonest first: the runs of the
# conversations the person can see. `situation` is one of SITUATIONS.
class Crm::Followups::Queue
  SITUATIONS = %w[scheduled awaiting_reply paused].freeze
  PER_PAGE = 25
  ORDER = Arel.sql('(crm_followup_runs.paused_at IS NOT NULL), ' \
                   'COALESCE(crm_followup_runs.wake_at, crm_followup_runs.created_at), crm_followup_runs.id')
  AWAITING_REPLY = "jsonb_exists(crm_followup_runs.state, 'awaiting_reply_since')".freeze

  def initialize(account:, user:, filters: {})
    @account = account
    @user = user
    @filters = filters
  end

  def visible_runs
    conversations = Conversations::PermissionFilterService.new(@account.conversations, @user, @account).perform
    CrmFollowupRun.where(account_id: @account.id, conversation_id: conversations.select(:id))
  end

  # Flows with something in progress that the person can see (for the filter).
  def flows
    CrmFollowupFlow.where(id: visible_runs.active.select(:flow_id)).order(:name, :id)
  end

  # A page past the end (the last runs of it just finished) gives the last one.
  def page
    @page ||= begin
      wanted = [@filters[:page].to_i, 1].max
      last = [runs.page(1).per(PER_PAGE).total_pages, 1].max
      runs.order(ORDER).page([wanted, last].min).per(PER_PAGE)
          .includes(:flow, :started_by, conversation: [:contact, :assignee, :inbox, { contact_inbox: :whatsapp_service_window }])
    end
  end

  private

  def runs
    @runs ||= by_contact(by_situation(by_flow(visible_runs.active)))
  end

  def by_flow(scope)
    @filters[:flow_id].present? ? scope.where(flow_id: @filters[:flow_id]) : scope
  end

  def by_situation(scope)
    case @filters[:situation]
    when 'paused' then scope.where.not(paused_at: nil)
    when 'awaiting_reply' then scope.where(paused_at: nil).where(AWAITING_REPLY)
    when 'scheduled' then scope.where(paused_at: nil).where.not(AWAITING_REPLY)
    else scope
    end
  end

  # Name, e-mail or phone of the contact, or the number of the conversation.
  def by_contact(scope)
    query = @filters[:q].to_s.strip.delete_prefix('#')
    return scope if query.blank?

    like = "%#{ActiveRecord::Base.sanitize_sql_like(query)}%"
    contacts = @account.contacts.where('contacts.name ILIKE :q OR contacts.email ILIKE :q OR contacts.phone_number ILIKE :q', q: like)
    scope.joins(:conversation)
         .where('conversations.contact_id IN (:contacts) OR conversations.display_id::text = :number', contacts: contacts.select(:id), number: query)
  end
end
