# The names of what the audits of one page mention: the record itself and the inbox, the team, the person... in its
# changes. Read when the page is shown, so a contact keeps no name in the audit (LGPD) and has it on the screen while
# it exists. A record that was deleted has the name that its own audit kept.
class AuditLogs::Names
  # key in the changes => type
  MENTIONS = { 'inbox_id' => 'Inbox', 'team_id' => 'Team', 'user_id' => 'User', 'contact_id' => 'Contact', 'funnel_id' => 'CrmFunnel',
               'crm_ai_agent_id' => 'CrmAiAgent', 'crm_ai_router_id' => 'CrmAiRouter', 'chatbot_id' => 'CrmChatbot' }.freeze
  # Have no name to show, or the screen says it in another way.
  UNNAMED = %w[User SuperAdmin AccountUser Account Conversation Message].freeze

  def initialize(account_id)
    @account_id = account_id
    @found = {}
  end

  # { record: 'Suporte', inbox_id: 'WhatsApp', user_id: 'Ana' }, with what is known.
  def of(audit)
    changes = audit.audited_changes || {}
    mentions = MENTIONS.filter_map do |key, type|
      id = last(changes[key])
      [key.to_sym, find(type, id)] if id.is_a?(Integer)
    end
    mentions = mentions.to_h
    mentions[:inbox_id] = comment_place(changes['inbox_id']) if audit.auditable_type == 'InstagramComment'
    { record: record(audit), **mentions }.compact
  end

  def person(id)
    find('User', id) if id
  end

  private

  # A comment of a page is on Facebook, not in the chats that name its inbox.
  def comment_place(inbox_id)
    inbox = Inbox.find_by(account_id: @account_id, id: inbox_id)
    inbox ? InstagramCommentPresenter.place(inbox) : find('Inbox', inbox_id)
  end

  def record(audit)
    return if UNNAMED.include?(audit.auditable_type)

    changes = audit.audited_changes || {}
    (changes['record_name'] || last(changes['name']) || audit.auditable.try(:name) || audit.auditable.try(:title)).presence
  end

  # The changes of an update are [before, after].
  def last(value)
    value.is_a?(Array) ? value.last : value
  end

  def find(type, id)
    key = [type, id]
    @found[key] = (type == 'User' ? User.find_by(id: id)&.available_name : record_name(type, id)) unless @found.key?(key)
    @found[key]
  end

  def record_name(type, id)
    type.constantize.where(account_id: @account_id, id: id).pick(:name) || name_when_deleted(type, id)
  end

  # The name that the audit of its deletion kept.
  def name_when_deleted(type, id)
    changes = Audited::Audit.where(associated_type: 'Account', associated_id: @account_id, action: 'destroy',
                                   auditable_type: type, auditable_id: id).reorder(id: :desc).pick(:audited_changes)
    changes&.values_at('record_name', 'name')&.compact&.first
  end
end
