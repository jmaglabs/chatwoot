# Organizador do CRM: what to tidy in the contacts and funnels of the account.
#   - repeated contacts: the same Brazilian phone saved with and without the
#     ninth digit of mobiles (the account allows each exact number once), and
#     the same full name (two words or more) in two to five contacts, to check;
#   - incomplete records: leads with no phone and no e-mail, and contacts with
#     a phone or an e-mail but no name;
#   - stalled cards: open cards of the funnels the person may see that have
#     not changed stage for STALE_DAYS days.
# E-mails are unique per account (case-insensitive), so they never repeat.
#
# No AI call. It only lists and suggests: merging, completing or moving is
# done by a person on the screens the buttons open; nothing changes alone.
class Crm::AiTeam::Agents::Organizer
  KIND = 'organizer'.freeze
  STALE_DAYS = 14
  SHOWN = 10
  # The newest contacts read to look for repeated ones.
  SCAN = 50_000
  # More contacts than this with one name is a common name, not a repetition.
  MAX_SAME_NAME = 5

  def initialize(account:, user:)
    @account = account
    @user = user
  end

  def answer(question, **)
    found = { phones: phone_groups, names: name_groups, no_contact: leads_without_contact, no_name: contacts_without_name,
              stalled: stalled_cards }
    Crm::AiTeam::Reply.new(content: text(found).join("\n"), actions: actions(found, question), payload: { numbers: numbers(found) })
  end

  private

  def contacts
    @account.contacts
  end

  # The newest contacts, with only what the groups need.
  def scanned
    @scanned ||= contacts.reorder(id: :desc).limit(SCAN).pluck(:id, :name, :phone_number)
  end

  def phone_groups
    with_phone = scanned.select { |_id, _name, phone| phone.present? }
    groups(with_phone.group_by { |_id, _name, phone| phone_key(phone) }.values)
  end

  # +5521966777032 and +552166777032 are the same mobile: the key drops the 9.
  def phone_key(phone)
    digits = phone.to_s.delete('+')
    digits.length == 13 && digits.start_with?('55') && digits[4] == '9' ? "#{digits[0, 4]}#{digits[5..]}" : digits
  end

  def name_groups
    named = scanned.select { |_id, name, _phone| name_key(name).count(' ').positive? }
    groups(named.group_by { |_id, name, _phone| name_key(name) }.values.select { |rows| rows.size <= MAX_SAME_NAME })
  end

  def name_key(name)
    I18n.transliterate(name.to_s).downcase.gsub(/[^a-z0-9 ]/, ' ').squish
  end

  # Groups of two or more, the newest repetition first: [[id, name, phone], ...] each.
  def groups(candidates)
    candidates.select { |rows| rows.size > 1 }.sort_by { |rows| -rows.map(&:first).max }
  end

  def leads_without_contact
    contacts.where(contact_type: :lead).where(phone_number: [nil, ''], email: [nil, ''])
  end

  def contacts_without_name
    contacts.where(name: [nil, '']).where.not(phone_number: [nil, '']).or(contacts.where(name: [nil, '']).where.not(email: [nil, '']))
  end

  def stalled_cards
    funnels = CrmFunnelPolicy::Scope.new({ user: @user, account: @account, account_user: account_user },
                                         CrmFunnel.where(account_id: @account.id)).resolve
    CrmTask.where(account_id: @account.id, funnel_id: funnels.select(:id), closed_at: nil)
           .joins(:stage).merge(CrmFunnelStage.open).where(stage_entered_at: ..STALE_DAYS.days.ago)
  end

  def account_user
    @account.account_users.find_by(user_id: @user.id)
  end

  def numbers(found)
    { repeated_phones: found[:phones].size, repeated_names: found[:names].size, leads_without_contact: found[:no_contact].count,
      contacts_without_name: found[:no_name].count, stalled_cards: found[:stalled].count, stale_days: STALE_DAYS }
  end

  def text(found)
    counts = numbers(found)
    return [t('all_good', days: STALE_DAYS)] if counts.except(:stale_days).values.all?(&:zero?)

    [t('title'), repeated_line(counts), incomplete_line(counts), stalled_line(counts, found[:stalled]), '', t('safe'),
     next_step(counts)].compact
  end

  def repeated_line(counts)
    return t('repeated_none') if counts[:repeated_phones].zero? && counts[:repeated_names].zero?

    t('repeated', phones: counts[:repeated_phones], names: counts[:repeated_names])
  end

  def incomplete_line(counts)
    return t('incomplete_none') if counts[:leads_without_contact].zero? && counts[:contacts_without_name].zero?

    t('incomplete', leads: counts[:leads_without_contact], unnamed: counts[:contacts_without_name])
  end

  def stalled_line(counts, stalled)
    return t('stalled_none', days: STALE_DAYS) if counts[:stalled_cards].zero?

    oldest = stalled.reorder(:stage_entered_at, :id).first
    t('stalled', count: counts[:stalled_cards], days: STALE_DAYS, oldest: Crm::AiTeam.waited(oldest.stage_entered_at))
  end

  # The first that applies: repeated phones, stalled cards, incomplete records, repeated names.
  def next_step(counts)
    steps = { 'phones' => counts[:repeated_phones], 'stalled' => counts[:stalled_cards],
              'incomplete' => counts[:leads_without_contact] + counts[:contacts_without_name] }
    t("next_step.#{steps.find { |_key, count| count.positive? }&.first || 'names'}")
  end

  def actions(found, question)
    [
      contact_list('repeated', found[:phones] + found[:names]),
      contact_list('incomplete', singles(found[:no_contact]) + singles(found[:no_name])),
      stalled_list(found[:stalled]),
      { type: 'link', label: t('actions.open_contacts'), route: 'contacts_dashboard_index' },
      { type: 'schedule', label: I18n.t('crm_ai_team.actions.schedule_daily', hour: 8), agent_kind: KIND,
        prompt: question.to_s.truncate(CrmAiTeamSchedule.columns_hash['prompt'].limit), hour: 8 }
    ].compact
  end

  # The newest contacts of a scope, each as a group of one: [[[id, name, phone]], ...].
  def singles(scope)
    scope.reorder(id: :desc).limit(SHOWN).pluck(:id, :name, :phone_number).zip
  end

  # One line per group (or contact): the names, the phone and a link to the newest contact.
  def contact_list(key, groups)
    return if groups.empty?

    items = groups.first(SHOWN).map do |rows|
      newest = rows.max_by(&:first)
      { name: rows.map { |_id, name, _phone| name.presence || t('no_name') }.uniq.join(' · '),
        detail: [t('contacts', count: rows.size), rows.filter_map(&:third).uniq.join(', ').presence].compact.join(' · '),
        route: 'contacts_edit', params: { contactId: newest.first } }
    end
    { type: 'list', label: t("actions.#{key}"), items: items }
  end

  def stalled_list(stalled)
    cards = stalled.reorder(:stage_entered_at, :id).includes(:funnel, :stage).limit(SHOWN).to_a
    return if cards.empty?

    items = cards.map do |card|
      { name: card.title, detail: "#{card.funnel.name} › #{card.stage.name} · #{Crm::AiTeam.waited(card.stage_entered_at)}",
        route: 'crm_funnel', params: { funnelId: card.funnel_id } }
    end
    { type: 'list', label: t('actions.stalled'), items: items }
  end

  def t(key, **)
    I18n.t("crm_ai_team.organizer.#{key}", **)
  end
end
