# The first WhatsApp contact with qualified leads: who may get it and, once a
# person approved, the sending. Always with a person's approval, whatever the
# autonomy of the agent, and only with a template of
# Crm::AiTeam::Qualifier::Templates (approved by Meta, with a way out).
#
# Who may ask and approve it: an administrator, or a role ("Funções") with
# campaign_manage, the same rule of the campaigns; and only with templates of
# the inboxes the person is a member of (Templates.inboxes).
#
# Who gets it: qualified leads (hot and warm, unless asked otherwise) with a
# phone, never contacted, without a conversation, outside the Lista de
# bloqueio and without an opt-out. At most the daily limit of the agent
# (never more than MAX_DAILY) counting what went out today.
#
# Sending goes through the normal path: a conversation in the WhatsApp inbox
# of the template and the message in the outbound queue (Crm::Outbound,
# source ai_team), which applies the pause of the account, the opt-outs, the
# Lista de bloqueio and the safety brakes of the inbox once more.
#
#   first_contact = Crm::AiTeam::Qualifier::FirstContact.new(account)
#   first_contact.candidates(temperatures: [], limit: 20)  # => [{ 'contact_id' => 1, 'name' => ..., 'phone' => ..., 'note' => ... }]
#   first_contact.send!(template, leads, sender: user)    # => { 'queued' => 18, 'skipped' => { 'conversation' => 2 }, ... }
class Crm::AiTeam::Qualifier::FirstContact
  SOURCE_TYPE = 'ai_team'.freeze
  MAX_DAILY = 50
  DEFAULT_TEMPERATURES = %w[hot warm].freeze
  PERMISSION = 'campaign_manage'.freeze

  def self.allowed?(account_user)
    account_user.present? && account_user.allowed?(PERMISSION)
  end

  def initialize(account)
    @account = account
  end

  # How many may still go out today (agent limit, at most MAX_DAILY).
  def remaining_today
    [daily_limit - sent_today, 0].max
  end

  def daily_limit
    [CrmAiTeamAgent.for(@account, 'qualifier').daily_limit.to_i, MAX_DAILY].min
  end

  def sent_today
    today = Time.current.in_time_zone(Crm::AiTeam.timezone(@account)).beginning_of_day
    CrmOutboundMessage.where(account_id: @account.id, source_type: SOURCE_TYPE, created_at: today..)
                      .where.not(status: %i[cancelled skipped]).count
  end

  def candidates(temperatures:, limit:)
    temperatures = DEFAULT_TEMPERATURES if temperatures.blank?
    scope.where("contacts.additional_attributes -> 'qualifier' ->> 'temperature' IN (?)", temperatures)
         .order(Arel.sql("(contacts.additional_attributes -> 'qualifier' ->> 'score')::int DESC NULLS LAST, contacts.id"))
         .limit(limit * 2).to_a
         .reject { |contact| skip_reason(contact) }
         .first(limit).map { |contact| lead_of(contact) }
  end

  def send!(template, leads, sender:)
    @skipped = Hash.new(0)
    inbox, reason = sending_inbox(template, sender)
    return { 'queued' => 0, 'skipped' => { reason => leads.size } } if reason

    # Counted and queued inside one lock: approvals at the same moment never pass the limit of the day together.
    conversations = CrmAiTeamAgent.one_at_a_time(@account, 'qualifier') { queue(inbox, template, leads, sender) }
    { 'queued' => conversations.size, 'conversation_ids' => conversations.map(&:display_id), 'skipped' => @skipped.to_h }
  end

  private

  # The conversations of the leads queued, as many as the day still takes.
  def queue(inbox, template, leads, sender)
    room = remaining_today
    Array(leads).filter_map do |lead|
      next skip('daily_limit') if room <= 0

      conversation = send_one(inbox, template, lead, sender)
      room -= 1 if conversation
      conversation
    end
  end

  # The inbox of the template, or why nothing goes out: the account paused the sending, the person
  # lost campaign_manage or is not a member of the inbox (any more).
  def sending_inbox(template, sender)
    return [nil, 'paused'] if CrmSendSetting.paused?(@account.id)

    account_user = @account.account_users.find_by(user_id: sender&.id)
    return [nil, 'not_allowed'] unless self.class.allowed?(account_user)

    inbox = Crm::AiTeam::Qualifier::Templates.inboxes(@account, account_user).find_by(id: template['inbox_id'])
    inbox ? [inbox, nil] : [nil, 'template']
  end

  def scope
    Contact.where(account_id: @account.id, contact_type: :lead).where.not(phone_number: [nil, ''])
           .where("contacts.additional_attributes ? 'qualifier'")
           .where("NOT (contacts.additional_attributes -> 'qualifier' ? 'first_contact_at')")
           .where.not(id: Conversation.where(account_id: @account.id).select(:contact_id))
  end

  def skip_reason(contact)
    return 'no_phone' if contact.phone_number.blank?
    return 'contacted' if contact.additional_attributes.to_h.dig('qualifier', 'first_contact_at').present?
    return 'conversation' if Conversation.exists?(account_id: @account.id, contact_id: contact.id)
    return 'blacklist' if ContactBlacklist.blocked?(contact)

    'opted_out' if CrmContactOptOut.opted_out?(contact) || WhatsappMarketingPreference.opted_out?(contact.id)
  end

  def lead_of(contact)
    qualifier = contact.additional_attributes.to_h['qualifier'].to_h
    { 'contact_id' => contact.id, 'name' => contact.name, 'phone' => contact.phone_number,
      'score' => qualifier['score'], 'temperature' => qualifier['temperature'], 'summary' => qualifier['summary'] }.compact
  end

  def send_one(inbox, template, lead, sender)
    contact = @account.contacts.find_by(id: lead.to_h['contact_id'])
    reason = contact.nil? ? 'invalid' : skip_reason(contact)
    return skip(reason) if reason

    conversation = open_conversation(inbox, contact)
    rows = enqueue(conversation, template, contact, sender)
    return skip(not_sent_reason(rows)) if not_sent_reason(rows)

    mark_contacted(contact, template)
    conversation
  rescue ActiveRecord::RecordInvalid, ActionController::ParameterMissing
    skip('invalid')
  end

  # Why the queue did not take the message (paused account, opt-out...), or nil.
  def not_sent_reason(rows)
    return 'not_sent' if rows.empty?

    rows.first.error_code || 'not_sent' if rows.all?(&:skipped?)
  end

  def enqueue(conversation, template, contact, sender)
    name = name_of(contact)
    Crm::Outbound.enqueue(conversation: conversation, content: Crm::AiTeam::Qualifier::Templates.text_for(template, name),
                          source_type: SOURCE_TYPE, sender: sender,
                          payload: { 'template_params' => Crm::AiTeam::Qualifier::Templates.params_for(template, name) })
  end

  def skip(reason)
    @skipped[reason] += 1
    nil
  end

  def open_conversation(inbox, contact)
    contact_inbox = ContactInboxBuilder.new(contact: contact, inbox: inbox).perform
    ConversationBuilder.new(params: ActionController::Parameters.new({}), contact_inbox: contact_inbox).perform
  end

  def mark_contacted(contact, template)
    attributes = contact.additional_attributes.to_h
    attributes['qualifier'] = attributes['qualifier'].to_h.merge('first_contact_at' => Time.current.utc.iso8601,
                                                                 'first_contact_template' => template['name'])
    contact.update!(additional_attributes: attributes)
  end

  # The value of the template: the name of the lead (WhatsApp refuses an empty one).
  def name_of(contact)
    Crm::Followups::Template.plain(contact.name.to_s.squish).presence || I18n.t('crm_ai_team.qualifier.first_contact.no_name')
  end
end
