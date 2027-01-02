# What each agent of the Equipe de IA does and who may ask it.
#
# permission: what the person's role ("Funções") must allow (AccountUser#allowed?);
#             a list means all of them; 'administrator' means administrators only.
# available:  the agent is already part of this version; the others show on the
#             settings screen as "Em breve" and the Central does not route to them.
# acts:       it proposes or runs actions (autonomy applies); false = read only.
# suggests:   with acts false, it lists what to do and opens the screens, but
#             changes nothing (the settings show "Só sugere" instead of the levels).
# learns:     it keeps what it learns, after a person approves ('suggest') or by
#             itself ('auto', Crm::Ai::KnowledgeAutoSave): its autonomy says which.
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
#             "Avaliar" part of the Curador, Auditor e Treinador (one reading for
#             both); its row keeps its switch and its Instruções personalizadas.
#             The Treinador is the report of the questions customers repeat, in
#             the Central (answers_as).
# answers_as: a part with no chat of its own that still answers in the Central,
#             as the agent it is merged into: picked by its words or by old
#             chats and schedules, it needs that agent on and allowed.
# switch:     false = no switch of its own (the one of answers_as counts).
# never:      what it never does ('never_sends' when left out).
# shared:     it works for every system of the account (the Cérebro belongs to all of them), so a
#             person reaches it from any of them. The others read and write what is of the Chat
#             (conversations, contacts, funnels, reports, AI agents) and exist only for who has the Chat.
module Crm::AiTeam::Catalog
  AGENTS = {
    'coordinator' => { permission: 'administrator', available: true, acts: true, instructions: true, autonomies: %w[suggest auto],
                       rules: %w[alone_coordinator], never: 'never_coordinator' },
    'analyst' => { permission: 'report_manage', available: true, acts: false, instructions: true, rules: %w[totals_only] },
    'prospector' => { permission: 'contact_edit', available: true, acts: true, rules: %w[alone_prospector], ai: 'serper' },
    'qualifier' => { permission: %w[contact_view contact_edit], available: true, acts: true, instructions: true,
                     rules: %w[alone_qualifier], never: 'first_contact' },
    'supervisor' => { permission: 'attendance_view', available: true, acts: false, suggests: true },
    'organizer' => { permission: %w[contact_view contact_edit], available: true, acts: false, suggests: true },
    'trainer' => { permission: 'administrator', available: true, acts: false, suggests: true, chat: false, rules: %w[hides_data],
                   merged_into: 'curator', answers_as: 'curator', switch: false },
    'curator' => { permission: 'administrator', available: true, acts: false, suggests: true, learns: true, instructions: true,
                   autonomies: %w[suggest auto], shared: true,
                   rules: %w[curator_reads curator_audits auditor_learns curator_trains hides_data], ai: 'uses_ai_budget' },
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

  # Whether it works for every system: its own flag, or the one of the agent whose card shows it.
  def shared?(kind)
    AGENTS.dig(merged_into(kind) || kind.to_s, :shared) == true
  end

  def shared_kinds
    AGENTS.keys.select { |kind| shared?(kind) }
  end

  # Whether the person reaches the agent from the systems they have: the shared ones always, the others with the Chat.
  def within_reach?(account_user, kind)
    shared?(kind) || account_user.system?(AccountSystems::CHAT)
  end

  # Whether this person may ask the agent (whatever it is switched on or not).
  def allowed?(account_user, kind)
    return false if account_user.nil? || !AGENTS.key?(kind.to_s) || !within_reach?(account_user, kind)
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
    [answers?(kind) ? "central_#{kind}" : 'daily_audit', mode_rule(agent), *agent[:rules], ai_rule(kind),
     ('autonomies' if agent[:acts]), agent[:never] || 'never_sends', answers?(kind) ? 'who' : 'admins_only'].compact
  end

  def ai_rule(kind)
    info(kind)[:ai] || (instructions?(kind) ? 'uses_ai' : 'no_ai')
  end

  # The agent whose card shows this one (nil: its own card).
  def merged_into(kind)
    AGENTS.dig(kind.to_s, :merged_into)
  end

  # The agent that answers for this one in the Central (itself when it has its own chat).
  def chat_host(kind)
    AGENTS.dig(kind.to_s, :answers_as) || kind.to_s
  end

  # The parts that answer as this agent in the Central ('curator' => ['trainer']).
  def chat_parts(kind)
    AGENTS.select { |_part, info| info[:answers_as] == kind.to_s }.keys
  end

  # Whether a question may go to it in the Central: its own chat or the one it answers as.
  def answers?(kind)
    chat?(chat_host(kind))
  end

  def own_switch?(kind)
    AGENTS.dig(kind.to_s, :switch) != false
  end

  # Nil for the ones that act: their own rule (alone_...) says how far they go.
  def mode_rule(agent)
    return if agent[:acts]
    return 'learns_by_choice' if agent[:learns]
    return 'suggests_only' if agent[:suggests]

    agent[:chat] == false ? 'rates_only' : 'reads_only'
  end
end
