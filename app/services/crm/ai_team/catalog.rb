# What each agent of the Equipe de IA does and who may ask it.
#
# permission: what the person's role ("Funções") must allow (AccountUser#allowed?);
#             'administrator' means administrators only.
# available:  the agent is already part of this version; the others show on the
#             settings screen as "Em breve" and the Central does not route to them.
# acts:       it proposes or runs actions (autonomy applies); false = read only.
# suggests:   with acts false, it lists what to do and opens the screens, but
#             changes nothing (the settings show "Só sugere" instead of the levels).
module Crm::AiTeam::Catalog
  AGENTS = {
    'analyst' => { permission: 'report_manage', available: true, acts: false },
    'prospector' => { permission: 'contact_edit', available: true, acts: true },
    'qualifier' => { permission: 'contact_edit', available: false, acts: true },
    'supervisor' => { permission: 'attendance_view', available: true, acts: false, suggests: true },
    'organizer' => { permission: 'contact_edit', available: true, acts: false, suggests: true },
    'trainer' => { permission: 'administrator', available: true, acts: false, suggests: true }
  }.freeze

  module_function

  def info(kind)
    AGENTS.fetch(kind.to_s)
  end

  def available?(kind)
    AGENTS.dig(kind.to_s, :available) == true
  end

  def available_kinds
    AGENTS.select { |_kind, info| info[:available] }.keys
  end

  # Whether this person may ask the agent (whatever it is switched on or not).
  def allowed?(account_user, kind)
    return false if account_user.nil? || !AGENTS.key?(kind.to_s)
    return true if account_user.administrator?

    permission = info(kind)[:permission]
    permission != 'administrator' && account_user.allowed?(permission)
  end

  # Agents this person can use now: in this version, switched on and allowed.
  def usable_kinds(account_user)
    agents = CrmAiTeamAgent.all_for(account_user.account).index_by(&:kind)
    available_kinds.select { |kind| agents[kind].enabled? && allowed?(account_user, kind) }
  end
end
