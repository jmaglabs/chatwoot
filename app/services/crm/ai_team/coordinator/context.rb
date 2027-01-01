# What the general agent reads before it answers: the goals of the month
# (CRM > Metas), the numbers of the account (totals only, as the Analista), the
# team of AI agents, the last deliveries and the company memory. No customer
# text, names of contacts, phone numbers or e-mails.
class Crm::AiTeam::Coordinator::Context
  MAX_TASKS = 5
  MAX_AGENTS = 40
  AGENT_SUMMARY = 300
  RECENT = 10

  RULES = <<~TEXT.freeze
    You are the general agent of this company: you coordinate its team of AI agents. You talk with the owner or an administrator of the
    company, not with a customer. Read the goals, the numbers and the team below, and answer in the language of the request, short and
    concrete.
    When the request asks to work towards something (a goal, a plan, a campaign, the routine of the week), split the work in at most
    #{MAX_TASKS} tasks, each one for the agent of the team that fits best. Write each task request complete: the agent does not see this
    conversation, the goals or the numbers, so put in it the context it needs. The agents only write material: nothing is published,
    sent or bought.
    Never invent numbers or facts. If there is no goal, say so and suggest setting it in CRM > Goals. When you only answer a question,
    or something essential is missing, send no task.
    Answer with JSON only: {"reply": "your answer in Markdown", "tasks": [{"agent_id": 1, "title": "short title", "request": "..."}]}
  TEXT

  def initialize(account, now: Time.current)
    @account = account
    @now = now.in_time_zone(Crm::AiTeam.timezone(account))
  end

  def agents
    @agents ||= CrmAiAgent.where(account_id: @account.id).order(:id).limit(MAX_AGENTS).to_a
  end

  def system
    [RULES, goals_section, numbers_section, team_section, deliveries_section, Crm::Ai::CompanyFacts.new(@account).section,
     CrmAiTeamAgent.instructions_section(@account, Crm::AiTeam::Agents::Coordinator::KIND)].compact.join("\n\n")
  end

  private

  def goals_section
    head = "## Goals of the month\nToday is #{@now.to_date.iso8601}, day #{@now.day} of #{@now.end_of_month.day}."
    return "#{head}\nThe Goals screen is switched off for this account." unless AccountModules.enabled?(@account, 'crm_funnels')

    team = Crm::Goals::ProgressService.new(account: @account, month: @now.to_date).perform[:team]
    lines = [goal_line('Deals won', team[:won_count], team[:goals]['won_count']),
             goal_line('Value won', money(team[:won_value_cents]), team[:goals]['won_value'], money: true)]
    "#{head}\n#{lines.join("\n")}"
  end

  def goal_line(label, done, goal, money: false)
    return "- #{label}: #{done} this month, no goal set" if goal.nil?

    target = money ? money(goal[:target]) : goal[:target]
    "- #{label}: #{done} of a goal of #{target} (#{goal[:percent]}%)"
  end

  # In the currency of the account, without the symbol.
  def money(cents)
    format('%.2f', cents.to_i / 100.0)
  end

  def numbers_section
    data = Crm::AiTeam::AnalystData.new(@account, Crm::AiTeam::Period.new('this_month', @account, now: @now)).build
    "## Numbers of this month (JSON)\n#{data.to_json}"
  end

  def team_section
    return "## Team of AI agents\nThere is no agent yet: send no task and suggest hiring one in the agent store." if agents.empty?

    lines = agents.map do |agent|
      "- agent_id #{agent.id}: #{agent.name}. #{agent.instructions.to_s.squish.truncate(AGENT_SUMMARY)}"
    end
    "## Team of AI agents\n#{lines.join("\n")}"
  end

  def deliveries_section
    list = CrmAiDelivery.where(account_id: @account.id).recent_first.limit(RECENT)
    return if list.empty?

    lines = list.map { |item| "- #{item.created_at.to_date.iso8601} #{item.agent_name}: #{item.title} (#{item.status})" }
    "## Latest work asked to the agents\n#{lines.join("\n")}"
  end
end
