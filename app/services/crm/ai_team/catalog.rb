# What each agent of the Equipe de IA does and who may ask it.
#
# permission: what the person's role ("Funções") must allow (AccountUser#allowed?);
#             a list means all of them; 'administrator' means administrators only.
# available:  the agent is already part of this version; the others show on the
#             settings screen as "Em breve" and the Central does not route to them.
# acts:       it proposes or runs actions (autonomy applies); false = read only.
# suggests:   with acts false, it lists what to do and opens the screens, but
#             changes nothing (the settings show "Só sugere" instead of the levels).
# instructions: it writes with the AI, so the Instruções personalizadas of an
#             administrator go into its prompt; the others follow fixed rules.
# chat:       false = not asked in the Central de IA (the Auditor works on its
#             own, once a day, with the criteria of the audit).
# autonomies: the levels it may have (all of CrmAiTeamAgent::AUTONOMIES when
#             left out); the Criador de agentes never goes past "Age com limite".
# rules:     what only its code says, for the "Regras fixas" of its details
#             (see .rules, which adds what the flags above say).
# ai:         the rule about the AI ('uses_ai' with instructions, else 'no_ai', when left out).
# merged_into: shown inside the card of another agent: the Auditor is the
#             "Avaliar" part of the Curador e Auditor (one reading for both);
#             its row keeps its switch and its Instruções personalizadas.
# never:      what it never does ('never_sends' when left out).
module Crm::AiTeam::Catalog
  AGENTS = {
    'analyst' => { permission: 'report_manage', available: true, acts: false, instructions: true, rules: %w[totals_only] },
    'prospector' => { permission: 'contact_edit', available: true, acts: true, rules: %w[alone_prospector], ai: 'serper' },
    'qualifier' => { permission: %w[contact_view contact_edit], available: true, acts: true, instructions: true,
                     rules: %w[alone_qualifier], never: 'first_contact' },
    'supervisor' => { permission: 'attendance_view', available: true, acts: false, suggests: true },
    'organizer' => { permission: %w[contact_view contact_edit], available: true, acts: false, suggests: true },
    'trainer' => { permission: 'administrator', available: true, acts: false, suggests: true, rules: %w[hides_data] },
    'curator' => { permission: 'administrator', available: true, acts: false, suggests: true, instructions: true,
                   rules: %w[curator_reads curator_audits auditor_learns], ai: 'uses_ai_budget' },
    'builder' => { permission: 'ai_agent_manage', available: true, acts: true, instructions: true, autonomies: %w[suggest limited],
                   rules: %w[alone_builder], never: 'never_builder' },
    'auditor' => { permission: 'administrator', available: true, acts: false, instructions: true, chat: false,
                   rules: %w[auditor_learns], merged_into: 'curator' }
  }.freeze

  module_function

  def info(kind)
    AGENTS.fetch(kind.to_s)
  end

  # The permission as one text for the screens ("contact_view,contact_edit").
  def permission_label(kind)
    Array(info(kind)[:permission]).join(',')
  end

  def available?(kind)
    AGENTS.dig(kind.to_s, :available) == true
  end

  def available_kinds
    AGENTS.select { |_kind, info| info[:available] }.keys
  end

  # Whether the Central de IA asks it (all but the Auditor).
  def chat?(kind)
    AGENTS.key?(kind.to_s) && info(kind)[:chat] != false
  end

  def autonomies(kind)
    AGENTS.dig(kind.to_s, :autonomies) || CrmAiTeamAgent::AUTONOMIES
  end

  def instructions?(kind)
    AGENTS.dig(kind.to_s, :instructions) == true
  end

  # Whether this person may ask the agent (whatever it is switched on or not).
  def allowed?(account_user, kind)
    return false if account_user.nil? || !AGENTS.key?(kind.to_s)
    return true if account_user.administrator?

    permissions = Array(info(kind)[:permission])
    permissions.exclude?('administrator') && permissions.all? { |permission| account_user.allowed?(permission) }
  end

  # Agents this person can ask now in the Central: in this version, switched
  # on and allowed.
  def usable_kinds(account_user)
    agents = CrmAiTeamAgent.all_for(account_user.account).index_by(&:kind)
    available_kinds.select { |kind| chat?(kind) && agents[kind].switched_on? && allowed?(account_user, kind) }
  end

  # The "Regras fixas" of the details of the agent, in order: when it answers,
  # what it does alone and what waits for a person, the AI, its autonomies,
  # what it never does and who may ask. Keys of CRM_AI_TEAM.RULES on the
  # screens, so the summary follows these flags when they change.
  def rules(kind)
    agent = info(kind)
    [chat?(kind) ? "central_#{kind}" : 'daily_audit', mode_rule(agent), *agent[:rules], ai_rule(kind),
     ('autonomies' if agent[:acts]), agent[:never] || 'never_sends', chat?(kind) ? 'who' : 'admins_only'].compact
  end

  def ai_rule(kind)
    info(kind)[:ai] || (instructions?(kind) ? 'uses_ai' : 'no_ai')
  end

  # The agent whose card shows this one (nil: its own card).
  def merged_into(kind)
    AGENTS.dig(kind.to_s, :merged_into)
  end

  # Nil for the ones that act: their own rule (alone_...) says how far they go.
  def mode_rule(agent)
    return if agent[:acts]
    return 'suggests_only' if agent[:suggests]

    agent[:chat] == false ? 'rates_only' : 'reads_only'
  end
end
