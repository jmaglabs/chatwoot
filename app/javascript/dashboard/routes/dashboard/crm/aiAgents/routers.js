import { idOrNull } from './helpers';

// The same limits of the server (CrmAiRouter and CrmAiRouterIntent).
export const ROUTER_LIMITS = {
  NAME: 80,
  INTENTS: 20,
  INTENT_NAME: 80,
  INTENT_DESCRIPTION: 500,
  EXAMPLES: 10,
  EXAMPLE: 200,
  CONTEXT_MESSAGES: 16,
  SWITCH_MESSAGE: 1000,
  TEST_MESSAGE: 2000,
};

let lastKey = 0;
const newKey = () => {
  lastKey += 1;
  return lastKey;
};

// key: of the row on the screen. examples: one sentence per line.
export const emptyIntent = () => ({
  key: newKey(),
  id: null,
  agent_id: null,
  name: '',
  description: '',
  examples: '',
  stage_id: null,
});

export const emptyRouter = () => ({
  name: '',
  provider: '',
  model: '',
  min_confidence: 60,
  context_messages: 8,
  fallback_agent_id: null,
  switch_message: '',
  intents: [],
});

export const formFromRouter = router => {
  const empty = emptyRouter();
  return {
    ...Object.fromEntries(
      Object.keys(empty).map(key => [key, router[key] ?? empty[key]])
    ),
    intents: (router.intents || []).map(intent => ({
      key: newKey(),
      id: intent.id,
      agent_id: intent.agent_id,
      name: intent.name,
      description: intent.description || '',
      examples: (intent.examples || []).join('\n'),
      stage_id: intent.stage_id ?? null,
    })),
  };
};

const exampleLines = text =>
  text
    .split('\n')
    .map(line => line.trim())
    .filter(Boolean);

// What is saved and what a test uses. The on/off switch is saved alone.
export const buildRouter = form => ({
  name: form.name.trim(),
  provider: form.provider || null,
  model: (form.model || '').trim() || null,
  min_confidence: idOrNull(form.min_confidence),
  context_messages: idOrNull(form.context_messages),
  fallback_agent_id: idOrNull(form.fallback_agent_id),
  switch_message: (form.switch_message || '').trim(),
  intents: form.intents.map(intent => ({
    ...(intent.id ? { id: intent.id } : {}),
    agent_id: idOrNull(intent.agent_id),
    name: intent.name.trim(),
    description: intent.description.trim(),
    examples: exampleLines(intent.examples),
    stage_id: idOrNull(intent.stage_id),
  })),
});

export const isIntentIncomplete = intent =>
  !intent.agent_id || !intent.name.trim() || !intent.description.trim();

// Choosing the agent fills the name and when to choose it, unless the person
// already wrote something of their own there.
export const withAgent = (intent, agentId, agents) => {
  const find = id => agents.find(agent => agent.id === id);
  const previous = find(intent.agent_id);
  const next = find(agentId);
  const fill = (text, before, after) =>
    !text.trim() || text === before ? after || '' : text;
  return {
    ...intent,
    agent_id: agentId,
    name: fill(intent.name, previous?.name, next?.name),
    description: fill(
      intent.description,
      previous?.routing_description,
      next?.routing_description
    ),
  };
};
