# The calls of the "Ligações" page: WhatsApp (WhatsappVoiceCall), phone (TwilioVoiceCall) and video
# (ConversationVideoCall) read together as one relation, newest first. The joined rows take the name of the
# `whatsapp_voice_calls` table, as in the calls report (Reports::CallsOverview), only to have a model to query with.
#
# Who sees what is decided here: administrators see every call of the account; agents see the calls of the
# conversations they can open (ConversationPolicy#show?: own inboxes or own teams). Filters, search, totals
# and filter options all start from those visible calls.
#
# Situations (the three tables use different words for the same thing):
#   live       ringing or in progress
#   answered   somebody answered (video: the guest joined)
#   missed     the customer called and nobody answered
#   no_answer  we called and the customer did not answer
#   rejected   one side declined, or the line was busy
#   failed     the call could not be completed
#
# The filter also takes `unreturned`: missed calls with no contact since then, that is, nobody called the
# customer back and no later call of theirs was answered.
class CallLogFinder
  SOURCES = %w[whatsapp twilio video].freeze
  SITUATIONS = %w[live answered missed no_answer rejected failed].freeze
  UNRETURNED = 'unreturned'.freeze
  DIRECTIONS = %w[inbound outbound].freeze
  SORTS = { 'created_at' => 'created_at', 'duration' => 'duration_seconds' }.freeze
  PER_PAGE = 25
  MAX_PAGE = 100_000
  MIN_NUMBER_DIGITS = 3
  CALL_NUMBER = /\A#\s*(\d+)\z/

  VOICE_SITUATION = <<~SQL.squish.freeze
    CASE WHEN status IN ('ringing', 'accepting', 'dialing', 'in_progress') THEN 'live'
         WHEN answered_at IS NOT NULL OR status = 'completed' THEN 'answered'
         WHEN status = 'missed' AND direction = 'outbound' THEN 'no_answer'
         ELSE status END
  SQL
  VOICE_COLUMNS = 'id, display_id, inbox_id, contact_id, conversation_id, agent_id, direction, created_at, duration_seconds'.freeze
  WHATSAPP_COLUMNS = <<~SQL.squish.freeze
    'whatsapp' AS source, #{VOICE_COLUMNS}, #{VOICE_SITUATION} AS situation,
    substring(details->>(CASE WHEN direction = 'outbound' THEN 'to' ELSE 'from' END) FROM '^[+]?[0-9]+$') AS number,
    (conversation_id IS NOT NULL AND COALESCE(details->'recording'->>'status' = 'ready', FALSE)) AS recorded
  SQL
  TWILIO_COLUMNS = <<~SQL.squish.freeze
    'twilio' AS source, #{VOICE_COLUMNS}, #{VOICE_SITUATION} AS situation,
    CASE WHEN direction = 'outbound' THEN to_number ELSE from_number END AS number,
    (recording_sid IS NOT NULL) AS recorded
  SQL
  # The guest joining starts the conversation; a room past its deadline is over even before the job closes it.
  VIDEO_COLUMNS = <<~SQL.squish.freeze
    'video' AS source, conversation_video_calls.id, conversation_video_calls.display_id, conversations.inbox_id, conversations.contact_id,
    conversation_video_calls.conversation_id, created_by_id AS agent_id, 'outbound' AS direction, conversation_video_calls.created_at,
    EXTRACT(EPOCH FROM (ended_at - guest_joined_at))::integer AS duration_seconds,
    CASE WHEN conversation_video_calls.status = 0 AND expires_at > (NOW() AT TIME ZONE 'UTC') THEN 'live'
         WHEN guest_joined_at IS NOT NULL THEN 'answered'
         ELSE 'no_answer' END AS situation,
    NULL AS number, FALSE AS recorded
  SQL
  TOTALS = <<~SQL.squish.freeze
    COUNT(*), COUNT(*) FILTER (WHERE situation = 'answered'), COUNT(*) FILTER (WHERE situation = 'missed'),
    AVG(duration_seconds) FILTER (WHERE situation = 'answered' AND duration_seconds > 0)
  SQL

  def initialize(account:, user:, params: {})
    @account = account
    @user = user
    @params = params
  end

  def page
    @params[:page].to_i.clamp(1, MAX_PAGE)
  end

  # One phone call for the panel of "Ligações" (CallLogsController#twilio_call), with the same visibility as the list:
  # by its id, or the call of a conversation (the one of message_id, else the latest).
  def twilio_call(id: nil, conversation_id: nil, message_id: nil)
    calls = TwilioVoiceCall.where(account_id: @account.id)
    calls = calls.where(conversation_id: open_conversations.select(:id)) unless administrator?
    return calls.find_by(id: id) if id.present?

    conversation = @account.conversations.find_by(display_id: conversation_id) if conversation_id.present?
    return if conversation.nil?

    calls = calls.where(conversation_id: conversation.id)
    (message_id.present? && calls.find_by(message_id: message_id)) || calls.order(id: :desc).first
  end

  # The calls of the page as [source, id], in order.
  def keys
    filtered.order(Arel.sql(sort_sql)).limit(PER_PAGE).offset((page - 1) * PER_PAGE).pluck(:source, :id)
  end

  def totals
    @totals ||= begin
      total, answered, missed, average = filtered.pick(Arel.sql(TOTALS))
      { total: total.to_i, answered: answered.to_i, missed: missed.to_i, avg_duration: average&.to_f&.round }
    end
  end

  # What the filters offer: only inboxes and agents that have a call this user can see.
  def options
    {
      inboxes: @account.inboxes.where(id: visible.distinct.pluck(:inbox_id)).includes(:channel).order_by_name,
      agents: User.where(id: visible.distinct.pluck(:agent_id).compact).sort_by { |agent| agent.available_name.to_s.downcase }
    }
  end

  private

  def filtered
    @filtered ||= by_search(by_period(by_choice(visible)))
  end

  # A value outside the list means a wrong link: it finds nothing instead of showing everything.
  def by_choice(calls)
    return without_return(calls.where(situation: 'missed', **choices.except(:situation))) if @params[:situation] == UNRETURNED

    calls.where(choices)
  end

  def choices
    words = %i[source situation direction].index_with { |key| @params[key].to_s.presence }
    ids = %i[inbox_id agent_id].index_with { |key| @params[key].presence&.to_i }
    recorded = true if ActiveModel::Type::Boolean.new.cast(@params[:recorded])
    { **words, **ids, recorded: recorded }.compact
  end

  # The later calls come from the whole account: a colleague may have called back from another inbox. Two
  # separate conditions, same contact and same number, so that the database can match each one by equality.
  def without_return(calls)
    returns = [whatsapp_calls, twilio_calls, video_calls].map { |source| by_period_start(source).to_sql }.join(' UNION ALL ')
    ['returns.contact_id = whatsapp_voice_calls.contact_id', "#{digits_of('returns')} = #{digits_of('whatsapp_voice_calls')}"]
      .reduce(calls) do |scope, same_customer|
        scope.where(<<~SQL.squish)
          NOT EXISTS (SELECT 1 FROM (#{returns}) AS returns
                      WHERE #{same_customer} AND returns.created_at > whatsapp_voice_calls.created_at
                        AND (returns.direction = 'outbound' OR returns.situation = 'answered'))
        SQL
      end
  end

  # Null for a hidden number ("anonymous", +266696687): two of them are not the same person, so they match nothing.
  def digits_of(table)
    digits = "regexp_replace(#{table}.number, '\\D', '', 'g')"
    hidden = ['', *TwilioVoice::Inbound::HIDDEN_NUMBERS.map { |number| number.delete('+') }]
    "(CASE WHEN #{digits} NOT IN (#{hidden.map { |number| "'#{number}'" }.join(', ')}) THEN #{digits} END)"
  end

  # A return comes after the missed call, so calls from before the period never matter.
  def by_period_start(calls)
    @params[:since].present? ? calls.where(calls.klass.arel_table[:created_at].gteq(time(@params[:since]))) : calls
  end

  def by_period(calls)
    calls = calls.where(created_at: time(@params[:since])..) if @params[:since].present?
    calls = calls.where(created_at: ..time(@params[:until])) if @params[:until].present?
    calls
  end

  # Seconds since 1970, as the other reports receive: the browser knows where the day starts for who is looking.
  def time(seconds)
    Time.zone.at(seconds.to_i.clamp(0, 32_503_680_000))
  end

  # "#12" is the number of the call. Otherwise the name of the contact, or the phone number with any punctuation:
  # "(11) 91234-5678" finds +5511912345678.
  def by_search(calls)
    query = @params[:q].to_s.strip
    return calls if query.blank?
    return calls.where(display_id: query[CALL_NUMBER, 1].to_i) if query.match?(CALL_NUMBER)

    contacts = @account.contacts.where('contacts.name ILIKE ?', like(query))
    return calls.where(contact_id: contacts.select(:id)) unless number?(query)

    digits = like(query.gsub(/\D/, ''))
    contacts = contacts.or(@account.contacts.where("regexp_replace(contacts.phone_number, '\\D', '', 'g') LIKE ?", digits))
    calls.where(contact_id: contacts.select(:id)).or(calls.where("regexp_replace(number, '\\D', '', 'g') LIKE ?", digits))
  end

  def number?(query)
    query.match?(/\A[\d\s()+.-]+\z/) && query.gsub(/\D/, '').length >= MIN_NUMBER_DIGITS
  end

  def like(text)
    "%#{ActiveRecord::Base.sanitize_sql_like(text)}%"
  end

  def sort_sql
    column = SORTS.fetch(@params[:sort].to_s.delete_prefix('-'), 'created_at')
    direction = @params[:sort].to_s.start_with?('-') || @params[:sort].blank? ? 'DESC' : 'ASC'
    "#{column} #{direction} NULLS LAST, created_at DESC, source, id DESC"
  end

  def visible
    @visible ||= WhatsappVoiceCall.from("(#{[whatsapp, twilio, video].map(&:to_sql).join(' UNION ALL ')}) AS whatsapp_voice_calls")
  end

  def whatsapp
    allowed(whatsapp_calls)
  end

  def twilio
    allowed(twilio_calls)
  end

  def video
    allowed(video_calls)
  end

  def whatsapp_calls
    WhatsappVoiceCall.where(account_id: @account.id).select(WHATSAPP_COLUMNS)
  end

  def twilio_calls
    TwilioVoiceCall.where(account_id: @account.id).select(TWILIO_COLUMNS)
  end

  def video_calls
    ConversationVideoCall.where(account_id: @account.id).joins(:conversation).select(VIDEO_COLUMNS)
  end

  def allowed(calls)
    administrator? ? calls : calls.where(conversation_id: open_conversations.select(:id))
  end

  def open_conversations
    conversations = @account.conversations
    open_to_user = conversations.where(inbox_id: @user.inboxes.where(account_id: @account.id).select(:id))
                                .or(conversations.where(team_id: @user.teams.where(account_id: @account.id).select(:id)))
    Conversations::RoleScope.new(account_user).apply(open_to_user)
  end

  def administrator?
    account_user&.administrator?
  end

  def account_user
    @account_user ||= @user.account_users.find_by(account_id: @account.id)
  end
end
