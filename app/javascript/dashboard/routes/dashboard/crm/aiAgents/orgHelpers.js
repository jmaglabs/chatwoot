// Organograma: the AI agents of the account by area, and the helpers of the
// Equipe de IA that show on it.
export const ORG_AREAS = ['marketing', 'sales', 'others'];

// templates: of the agent store, which says the area of each hired agent.
export const areasOf = (agents, templates) => {
  const areaByAgent = new Map(
    templates.filter(item => item.agent).map(item => [item.agent.id, item.area])
  );
  return ORG_AREAS.map(id => ({
    id,
    agents: agents.filter(
      agent => (areaByAgent.get(agent.id) || 'others') === id
    ),
  })).filter(area => area.agents.length);
};

// The Agente geral has its own place; the parts shown inside another agent
// and the ones not yet available stay out.
export const helpersOf = team =>
  team.filter(
    agent =>
      agent.kind !== 'coordinator' && agent.available && !agent.merged_into
  );

export const namesOf = (ids, agents) =>
  (ids || [])
    .map(id => agents.find(agent => agent.id === id)?.name)
    .filter(Boolean);
