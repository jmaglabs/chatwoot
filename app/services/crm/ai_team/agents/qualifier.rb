# Qualificador (SDR): researches the leads ("Qualifique os leads da última
# busca", "Qualifique 10 leads novos") and prepares the first WhatsApp contact
# with them ("Prepare o primeiro contato com os leads quentes").
#
# Qualifying: up to 20 leads not yet qualified (the ones the Prospector found
# first). For each, the public page of its site (Crm::AiTeam::Qualifier::Site)
# and one call to the AI of the account give a score from 0 to 100, the
# temperature, the segment, a summary and the reason. Writing them on the lead
# follows the autonomy: "Só sugere" proposes ("Salvar a qualificação de 8
# leads"); "Age com limite" (within business hours when set) and "Automático"
# save alone while the leads qualified today and this month stay within the
# limits of the agent.
#
# First contact: ALWAYS a proposal a person approves, whatever the autonomy
# ("Enviar o modelo X para 12 leads"), with an approved template that offers a
# way out, to at most the daily limit (Crm::AiTeam::Qualifier::FirstContact).
# Nothing is ever sent without that tap, and never an email. Only an
# administrator or a role with campaign_manage may ask for it, with the
# templates of the inboxes they are a member of.
class Crm::AiTeam::Agents::Qualifier
  KIND = 'qualifier'.freeze
  # The Central answers while the person waits: past this, the rest waits for another request.
  DEADLINE = 40.seconds
  SHOWN = 10

  def initialize(account:, user:)
    @account = account
    @user = user
  end

  def answer(question, **)
    @text = question.to_s
    @request = Crm::AiTeam::Qualifier::Request.parse(question)
    @request.first_contact? ? first_contact : qualify
  end

  private

  def agent
    @agent ||= CrmAiTeamAgent.for(@account, KIND)
  end

  # --- Qualifying -----------------------------------------------------------

  def qualify
    client = Crm::AiTeam.client(@account, source: agent)
    reason = blocked_reason(client)
    return ai_blocked(reason) if reason

    contacts = Crm::AiTeam::Qualifier::Leads.new(@account, @request).pick
    return reply(t(@request.last_search ? 'none_last_search' : 'none_to_qualify')) if contacts.empty?

    leads = score_all(contacts, Crm::AiTeam::Qualifier::Scorer.new(@account, client))
    return ai_blocked(@error || 'failed', status: 'error') if leads.empty?

    acts_alone?(leads.size) ? save_now(leads) : propose_save(leads)
  end

  def blocked_reason(client)
    Crm::AiTeam.provider_for(@account) ? client.blocked_reason : :provider_missing
  end

  # The scored leads, each with its note for the list.
  def score_all(contacts, scorer)
    scored(contacts, scorer).map { |lead| lead.merge('note' => note_of(lead, lead['segment'], lead['reason'])) }
  end

  def scored(contacts, scorer)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    @left = 0
    contacts.each_with_object([]) do |contact, leads|
      next @left += 1 if Process.clock_gettime(Process::CLOCK_MONOTONIC) - started > DEADLINE || @stop

      lead = score_one(contact, scorer)
      lead ? leads << lead : @failed = @failed.to_i + 1
    end
  end

  def score_one(contact, scorer)
    page = Crm::AiTeam::Qualifier::Site.read(website_of(contact))
    found = scorer.score(contact, page)
    if found.nil?
      @error = scorer.error
      # Over the budget or the AI switched off: the next ones would fail the same way.
      @stop = true unless @error == 'invalid_answer'
      return
    end

    { 'contact_id' => contact.id, 'name' => contact.name, 'phone' => contact.phone_number, 'website' => website_of(contact),
      'site_read' => page.present? }.compact.merge(found)
  end

  def website_of(contact)
    attributes = contact.additional_attributes.to_h
    attributes['website'].presence || attributes.dig('prospector', 'website').presence
  end

  # Autonomy: "Só sugere" always proposes; the others save alone within the limits.
  def acts_alone?(count)
    return false if agent.suggest_only? || !agent.enabled?
    return false if agent.autonomy == 'limited' && agent.business_hours_only && !Crm::AiTeam.business_hours?(@account)

    within_limits?(count)
  end

  # The leads qualified today and this month, plus these, stay within the limits of the agent.
  def within_limits?(count)
    today = Time.current.in_time_zone(Crm::AiTeam.timezone(@account)).beginning_of_day
    save = Crm::AiTeam::Qualifier::Save
    save.count_since(@account, today) + count <= agent.daily_limit &&
      save.count_since(@account, Crm::Ai::Budget.new(@account).month_range.first) + count <= agent.monthly_limit
  end

  def propose_save(leads)
    Crm::AiTeam::Reply.new(
      content: [scored_text(leads), t('save_note', count: leads.size)].join("\n\n"),
      actions: [{ type: 'approve', label: t('actions.save', count: leads.size), done_label: t('decision.saved') },
                list_action(leads),
                { type: 'reject', label: t('actions.reject'), done_label: t('decision.not_saved') }],
      activity_kind: 'proposal', activity_status: 'proposed',
      payload: { action: 'qualify', approve_label: t('actions.save', count: leads.size), leads: leads }
    )
  end

  def save_now(leads)
    result = Crm::AiTeam::Qualifier::Save.new(@account).save(leads)
    result['notice'] = t('saved', count: result['qualified'])
    Crm::AiTeam::Reply.new(
      content: [scored_text(leads), result['notice'], t('next_step')].join("\n\n"),
      actions: [list_action(leads), first_contact_action, leads_link],
      activity_kind: 'action', activity_status: 'done', payload: { action: 'qualify', leads: leads }, result: result
    )
  end

  def scored_text(leads)
    lines = [t('scored', count: leads.size)]
    lines += leads.sort_by { |lead| -lead['score'] }.first(SHOWN).map { |lead| "- #{lead_line(lead)}" }
    lines << t('more', count: leads.size - SHOWN) if leads.size > SHOWN
    lines << t('left', count: @left) if @left.positive?
    lines << t('failed', count: @failed) if @failed.to_i.positive?
    lines << t('public_data')
    lines.join("\n")
  end

  def lead_line(lead)
    site = lead['site_read'] ? '' : " (#{t('no_site')})"
    "**#{markdown_safe(lead['name'])}**: #{markdown_safe(note_of(lead, lead['summary']))}#{site}"
  end

  # "Nota 72/100 · Quente · ..." (the list shows it as plain text).
  def note_of(lead, *details)
    temperature = (I18n.t("crm_ai_team.qualifier.temperatures.#{lead['temperature']}") if lead['temperature'].present?)
    [(t('score', score: lead['score']) if lead['score']), temperature, *details].compact_blank.join(' · ')
  end

  def list_action(leads)
    items = leads.map { |lead| lead.slice('name', 'phone', 'website', 'note').compact }
    { type: 'list', label: t('actions.list'), items: items }
  end

  # --- First contact --------------------------------------------------------

  def first_contact
    return reply(t('first_contact.not_allowed')) unless Crm::AiTeam::Qualifier::FirstContact.allowed?(account_user)

    templates = Crm::AiTeam::Qualifier::Templates.usable(@account, account_user)
    return no_template if templates.empty?

    sender = Crm::AiTeam::Qualifier::FirstContact.new(@account)
    return reply(t('first_contact.daily_limit', limit: sender.daily_limit)) if sender.remaining_today.zero?

    leads = contact_candidates(sender)
    return reply(t('first_contact.no_leads')) if leads.empty?

    propose_contact(Crm::AiTeam::Qualifier::Templates.pick(templates, @text), templates,
                    leads.map { |lead| lead.merge('note' => note_of(lead, lead['summary'])) })
  end

  def contact_candidates(sender)
    sender.candidates(temperatures: @request.temperatures, limit: [@request.count, sender.remaining_today].min)
  end

  def propose_contact(template, templates, leads)
    label = t('first_contact.approve', template: template['name'], count: leads.size)
    Crm::AiTeam::Reply.new(
      content: contact_text(template, templates, leads),
      actions: [{ type: 'approve', label: label, done_label: t('decision.sent') },
                list_action(leads),
                { type: 'reject', label: t('actions.reject'), done_label: t('decision.not_sent') }],
      activity_kind: 'proposal', activity_status: 'proposed',
      payload: { action: 'first_contact', approve_label: label, template: template, leads: leads }
    )
  end

  def contact_text(template, templates, leads)
    lines = [t('first_contact.proposal', template: markdown_safe(template['name']), inbox: markdown_safe(template['inbox_name']),
                                         count: leads.size)]
    lines << "> #{markdown_safe(Crm::AiTeam::Qualifier::Templates.text_for(template, leads.first['name'])).gsub("\n", "\n> ")}"
    others = templates.pluck('name').uniq - [template['name']]
    lines << t('first_contact.others', list: others.map { |name| markdown_safe(name) }.join(', ')) if others.any?
    lines << t('first_contact.rules')
    lines.join("\n\n")
  end

  # Without a usable template: none in the account, or none in the inboxes of the person.
  def no_template
    key = account_user.administrator? ? 'no_template' : 'no_template_member'
    reply(t("first_contact.#{key}"), actions: [inboxes_link])
  end

  def account_user
    @account_user ||= @account.account_users.find_by(user_id: @user&.id)
  end

  def first_contact_action
    { type: 'ask', label: t('actions.first_contact'), prompt: t('first_contact.prompt'), agent_kind: KIND }
  end

  # --- Shared ---------------------------------------------------------------

  def reply(content, actions: [])
    Crm::AiTeam::Reply.new(content: content, actions: actions)
  end

  def ai_blocked(reason, status: 'blocked')
    key = %w[provider_missing disabled over_budget].include?(reason.to_s) ? reason.to_s : 'failed'
    Crm::AiTeam::Reply.new(content: t("blocked.#{key}"), status: status, error_code: reason.to_s,
                           actions: key == 'failed' ? [] : [settings_link])
  end

  # Names and texts come from Google Maps, the sites and the AI: never let them become links or formatting.
  def markdown_safe(text)
    text.to_s.gsub(/[\\`*_\[\]<>|#]/) { |char| "\\#{char}" }
  end

  def settings_link
    { type: 'link', label: t('actions.open_settings'), route: 'settings_ai' }
  end

  def leads_link
    { type: 'link', label: t('actions.open_leads'), route: 'leads_dashboard_index' }
  end

  def inboxes_link
    { type: 'link', label: t('actions.open_inboxes'), route: 'settings_inbox_list' }
  end

  def t(key, **)
    I18n.t("crm_ai_team.qualifier.#{key}", **)
  end
end
