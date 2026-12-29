# Who did what an activity line of a conversation tells ("Conversa foi reaberta por Ana"). The line keeps only its
# text, so the author is read by comparing the whole line with the texts of the locale files: one signed by a
# person (%{user_name}) or one the system writes by itself. The name has to be exactly the one of a single person of
# the account. Any other line has no author, so "Só pessoas" and "Uma pessoa" leave it out: the ones of somebody
# who left, of two people with the same name, imported or written in another language.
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
  SIGNED = 'conversations.activity'.freeze
  # Signed by an AI assistant or by nobody, although the text has a name.
  UNSIGNED = %i[captain macro].freeze
  AUTHOR = /%\{user_name\}/
  CONTENT = "COALESCE(messages.content, '')".freeze
  PLACEHOLDER = /%\{\w+\}/

  def initialize(account)
    @account = account
  end

  def actor(text)
    text = text.to_s
    return ActivityLog::Actor.automation if automatic.any? { |pattern| matcher(pattern).match?(text) }

    names.find { |name, _user| author(name).match?(text) }&.last&.then { |user| ActivityLog::Actor.person(user) }
  end

  def filters
    { people: ->(scope, id) { people(scope, id) }, automation: ->(scope, _id) { scope.where(automatic_sql) } }
  end

  private

  def people(scope, id)
    signers = id ? names.select { |_name, user| user.id == id } : names
    return scope.none if signers.empty?

    # First what leaves almost nothing to compare with the texts without a person.
    scope.where("#{CONTENT} ~* ?", "^#{signature(signers.map(&:first))}$").where.not(automatic_sql)
  end

  # [name, person]; a name that is of two people does not tell who it was. Nobody in a language without the texts.
  def names
    return [] if signed_texts.empty?

    @names ||= @account.users.where.not(name: [nil, '']).group_by { |user| user.name.downcase }.values.select(&:one?)
                       .map { |(user)| [user.name, user] }
  end

  def author(name)
    @authors ||= {}
    @authors[name] ||= /\A#{signature([name])}\z/im
  end

  # One expression for every signed text with one of the names, read the same by Ruby and by the database.
  # Texts with the same beginning or the same end share the names, to keep it short.
  def signature(names)
    people = any_of(names.map { |name| Regexp.escape(name) })
    any_of(signed.map { |before, after| "#{any_of(before)}#{people}#{any_of(after)}" })
  end

  # [beginnings, ends]: what comes before and after the name in the signed texts.
  def signed
    @signed ||= signed_texts.map { |text| around_author(text) }.group_by { |before, after| before if after.present? }
                            .values.map { |texts| texts.transpose.map(&:uniq) }
  end

  def around_author(text)
    text.split(AUTHOR, 2).map { |part| expression(part) }
  end

  def signed_texts
    @signed_texts ||= leaves(translation(SIGNED).try(:except, *UNSIGNED)).grep(AUTHOR)
  end

  def expression(text)
    text.split(PLACEHOLDER, -1).map { |part| Regexp.escape(part) }.join('.*')
  end

  def any_of(expressions)
    "(?:#{expressions.join('|')})"
  end

  # Parts of each text without a person, with anything between them.
  def automatic
    @automatic ||= AUTOMATIC.flat_map { |key| leaves(translation(key)) }.compact_blank.map { |text| text.split(PLACEHOLDER, -1) } +
                   signed_by_system + assigned_by_rule
  end

  def signed_by_system
    name = text('automation.system_name')
    name.blank? ? [] : [['', name, '']]
  end

  # The automatic distribution signs with the name of its rule.
  def assigned_by_rule
    text = text('conversations.activity.assignee.assigned').sub(AUTHOR) { text('auto_assignment.default_policy_name') }
    text.blank? ? [] : [text.split(PLACEHOLDER, -1)]
  end

  def automatic_sql
    patterns = automatic.map { |parts| parts.map { |part| ActiveRecord::Base.sanitize_sql_like(part) }.join('%') }
    Message.sanitize_sql(["#{CONTENT} ILIKE ANY (ARRAY[?])", patterns])
  end

  def matcher(parts)
    @matchers ||= {}
    @matchers[parts] ||= /\A#{parts.map { |part| Regexp.escape(part) }.join('.*')}\z/im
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
