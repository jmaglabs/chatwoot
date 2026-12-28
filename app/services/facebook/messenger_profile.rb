# What people see on Messenger before and beside the chat with the page: the greeting, the "Get started" button, ready
# questions and the fixed menu. Starts off. Meta gets everything first; it is only saved here when Meta takes it.
#
#   Facebook::MessengerProfile.new(channel).update(enabled: true, greeting: 'Oi!', questions: ['Qual o horário?'],
#                                                  menu: [{ title: 'Ver planos', url: nil }])
#
# A tap arrives as a message with the words of the button, so the chatbots of the inbox answer it by keyword.
# https://developers.facebook.com/docs/messenger-platform/reference/messenger-profile-api
class Facebook::MessengerProfile
  # The payload of every tap, so the message builder knows it is one of ours.
  TAP = 'chatwoot_profile_tap'.freeze
  PATH = 'me/messenger_profile'.freeze
  # The menu needs the "Get started" button: it goes first and leaves last.
  FIELDS = %w[persistent_menu ice_breakers greeting get_started].freeze
  LIMITS = { greeting: 160, questions: 4, question: 80, menu: 5, title: 30 }.freeze

  class Invalid < StandardError
    def initialize(reason, **limits)
      super(I18n.t("messenger_profile.errors.#{reason}", **limits))
    end
  end

  pattr_initialize :channel

  def settings
    saved = channel.messenger_profile
    { enabled: saved['enabled'] == true, greeting: saved['greeting'].to_s, questions: saved['questions'].to_a, menu: saved['menu'].to_a }
  end

  def update(wanted)
    wanted = clean(wanted)
    validate(wanted)
    wanted[:enabled] ? publish(wanted) : take_down
    channel.update!(messenger_profile: wanted)
  end

  # Never turned on from here: what another app may have there stays.
  def take_down
    remove(FIELDS) if settings[:enabled] || channel.messenger_profile['unconfirmed']
  end

  private

  def client
    @client ||= Instagram::GraphClient.new(channel)
  end

  def publish(wanted)
    fields = meta_fields(wanted)
    remove(FIELDS - fields.keys)
    client.post(PATH, fields)
  rescue Instagram::GraphClient::Error => e
    # Without an answer it may be on the page all the same: turning it off, or deleting the inbox, must take it from there.
    channel.update!(messenger_profile: channel.messenger_profile.merge('unconfirmed' => true)) if e.kind == :no_answer
    raise
  end

  def remove(fields)
    client.delete(PATH, { fields: fields }) if fields.any?
  end

  def meta_fields(wanted)
    {
      'get_started' => { payload: TAP },
      'greeting' => wanted[:greeting].presence && [{ locale: 'default', text: wanted[:greeting] }],
      'ice_breakers' => ice_breakers(wanted[:questions]),
      'persistent_menu' => persistent_menu(wanted[:menu])
    }.compact
  end

  def ice_breakers(questions)
    return if questions.empty?

    [{ locale: 'default', call_to_actions: questions.map { |question| { question: question, payload: TAP } } }]
  end

  def persistent_menu(menu)
    return if menu.empty?

    items = menu.map do |item|
      item['url'] ? { type: 'web_url', title: item['title'], url: item['url'] } : { type: 'postback', title: item['title'], payload: TAP }
    end
    [{ locale: 'default', composer_input_disabled: false, call_to_actions: items }]
  end

  # Rows left blank on the screen do not count.
  def clean(wanted)
    menu = Array(wanted[:menu]).map { |item| { 'title' => item[:title].to_s.squish, 'url' => item[:url].to_s.strip.presence } }
    { enabled: ActiveModel::Type::Boolean.new.cast(wanted[:enabled]) == true, greeting: wanted[:greeting].to_s.strip,
      questions: Array(wanted[:questions]).map { |question| question.to_s.squish }.compact_blank,
      menu: menu.reject { |item| item.values.all?(&:blank?) } }
  end

  def validate(wanted)
    limit(:greeting_too_long, :greeting, wanted[:greeting].length)
    limit(:questions_too_many, :questions, wanted[:questions].size)
    limit(:question_too_long, :question, *wanted[:questions].map(&:length))
    validate_menu(wanted[:menu])
  end

  def validate_menu(menu)
    titles, urls = %w[title url].map { |key| menu.pluck(key) }
    limit(:menu_too_many, :menu, menu.size)
    limit(:menu_title, :title, *titles.map(&:length))
    raise Invalid.new(:menu_title, count: LIMITS[:title]) if titles.any?(&:blank?)
    raise Invalid, :menu_url unless urls.compact.all? { |url| link?(url) }
  end

  def limit(reason, name, *sizes)
    raise Invalid.new(reason, count: LIMITS[name]) if sizes.any? { |size| size > LIMITS[name] }
  end

  def link?(url)
    uri = URI.parse(url)
    uri.is_a?(URI::HTTP) && uri.host.present?
  rescue URI::InvalidURIError
    false
  end
end
