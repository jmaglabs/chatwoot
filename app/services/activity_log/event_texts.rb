# Who did what an activity line of a conversation tells ("Conversa foi reaberta por Ana"). The line keeps only its
# text, so the author is read from it: a person of the account at the start or after "por", or one of the texts
# the system writes by itself. Any other line (such as an imported one, of somebody who is not in the account) is
# shown with no author.
class ActivityLog::EventTexts
  # Texts without a person, as in the locale files (a key with others below it takes them all).
  AUTOMATIC = %w[
    conversations.activity.agent_bot conversations.activity.auto_resolution_message conversations.activity.auto_resolve
    conversations.activity.captain.auto_opened_after_agent_reply conversations.activity.csat conversations.activity.macro
    conversations.activity.status.auto_resolved_days conversations.activity.status.auto_resolved_hours
    conversations.activity.status.auto_resolved_minutes conversations.activity.status.contact_resolved
    conversations.activity.status.system_auto_open conversations.activity.whatsapp_call
    crm_ai_agents.activity contact_blacklist.notices whatsapp_marketing_preferences.stopped
    whatsapp_marketing_preferences.resumed whatsapp_voice_calls.permission.reply
  ].freeze
  PLACEHOLDER = /%\{\w+\}/

  def initialize(account)
    @account = account
  end

  def actor(text)
    text = text.to_s
    return ActivityLog::Actor.automation if text.include?(system_name) || automatic.any? { |pattern| matcher(pattern).match?(text) }

    names.each { |name, user| return ActivityLog::Actor.person(user) if signed?(text, name) }
    nil
  end

  def filters
    { people: ->(scope, id) { people(scope, id) }, automation: ->(scope, _id) { scope.where(automatic_sql) } }
  end

  private

  def people(scope, id)
    return scope.where.not(automatic_sql) if id.nil?

    own = names.filter_map { |name, user| name if user.id == id }
    return scope.none if own.empty?

    scope.where.not(automatic_sql).where(any_like(own.flat_map { |name| signatures(name) }))
  end

  # Longest name first: "Ana Paula" before "Ana".
  def names
    @names ||= @account.users.to_a.flat_map { |user| [user.name, user.display_name].compact_blank.uniq.map { |name| [name, user] } }
                       .sort_by { |name, _user| -name.length }
  end

  def signed?(text, name)
    quoted = Regexp.escape(name)
    /\A#{quoted}(?!\p{Alnum})|\s#{Regexp.escape(by)}\s#{quoted}(?!\p{Alnum})/i.match?(text)
  end

  def signatures(name)
    name = escape(name)
    ["#{name} %", "% #{by} #{name}", "% #{by} #{name} %", "% #{by} #{name}:%"]
  end

  # "por", as the texts of the account say it.
  def by
    @by ||= text('conversations.activity.status.open')[/(\S+)\s%\{user_name\}/, 1] || 'por'
  end

  def system_name
    @system_name ||= text('automation.system_name')
  end

  def automatic
    @automatic ||= AUTOMATIC.flat_map { |key| leaves(translation(key)) }.compact_blank
  end

  def automatic_sql
    @automatic_sql ||= any_like(automatic.map { |text| text.split(PLACEHOLDER, -1).map { |part| escape(part) }.join('%') } +
                                ["%#{escape(system_name)}%"])
  end

  def any_like(patterns)
    Message.sanitize_sql(['COALESCE(messages.content, \'\') ILIKE ANY (ARRAY[?])', patterns])
  end

  def matcher(text)
    @matchers ||= {}
    @matchers[text] ||= /\A#{text.split(PLACEHOLDER, -1).map { |part| Regexp.escape(part) }.join('.*')}\z/im
  end

  def escape(text)
    ActiveRecord::Base.sanitize_sql_like(text)
  end

  def leaves(value)
    value.is_a?(Hash) ? value.values.flat_map { |item| leaves(item) } : Array(value).grep(String)
  end

  def text(key)
    translation(key).to_s
  end

  def translation(key)
    I18n.t(key, locale: @account.locale.presence || I18n.default_locale, default: '')
  end
end
