# The systems of the product: each one has its own home and menu, all under the same login
# (Chat, Social media and Short links). An administrator gives them to each person of the account
# (AccountUser#systems) and always has all of them.
#
# Short links exist only when the installation has an address for them (ShortLinks): without it
# nobody has that system, whatever was given.
#
# The API refuses what belongs to a system the person does not have (AccountSystemGuard), and
# the realtime events of that system do not reach them (cable_tokens).
module AccountSystems
  CHAT = 'chat'.freeze
  SOCIAL = 'social'.freeze
  LINKS = 'links'.freeze
  NAMES = [CHAT, SOCIAL, LINKS].freeze
  # Whatever declares no system belongs to the Chat.
  DEFAULT = CHAT
  REFUSED_CODE = 'system_not_allowed'.freeze
  UNAVAILABLE_CODE = 'system_unavailable'.freeze

  # Realtime events of a system other than the Chat.
  EVENT_SYSTEMS = {
    'instagram_comments.updated' => SOCIAL,
    'google_business_reviews.updated' => SOCIAL
  }.freeze
  # Realtime events everyone gets, whatever their systems.
  SHARED_EVENTS = %w[account.cache_invalidated crm.ai_budget_alert.updated].freeze

  module_function

  # The systems this installation has.
  def available
    ShortLinks.enabled? ? NAMES : NAMES - [LINKS]
  end

  def available?(name)
    available.include?(name.to_s)
  end

  def label(name, locale: I18n.locale)
    I18n.t("account_systems.#{name}.name", locale: locale)
  end

  def event_system(event_name)
    return if SHARED_EVENTS.include?(event_name.to_s)

    EVENT_SYSTEMS.fetch(event_name.to_s, DEFAULT)
  end

  # Of these pubsub tokens, the ones that get a realtime event of the account: people without
  # the system of the event are left out. Contacts and whole-account streams stay as they are.
  def cable_tokens(tokens, event_name, account_id)
    system = event_system(event_name)
    return tokens if tokens.blank? || account_id.blank? || system.nil?

    outside = User.where(id: AccountUser.where(account_id: account_id).without_system(system).select(:user_id)).pluck(:pubsub_token)
    outside.empty? ? tokens : tokens - outside
  end
end
