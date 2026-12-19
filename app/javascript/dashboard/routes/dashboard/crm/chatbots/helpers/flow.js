import {
  BLOCK_EXITS,
  CONTACT_FIELD_ANSWERS,
  ATTRIBUTE_ANSWERS,
  WAIT_UNIT_SECONDS,
} from './constants';

// Pure helpers over the flow JSON (see Crm::Chatbots::Flow). An exit without
// a block ("" or null) passes the conversation to the AI agents of the inbox
// or, without them, to the team.

export const emptyFlow = () => ({ triggers: [], start: null, blocks: [] });

// Fills what an old or half-made flow may be missing.
export const normalizeFlow = flow => ({
  triggers: Array.isArray(flow?.triggers) ? flow.triggers : [],
  start: flow?.start || null,
  blocks: Array.isArray(flow?.blocks) ? flow.blocks : [],
});

// Ids follow /\A[A-Za-z0-9_-]{1,40}\z/ and never repeat in the flow.
export const newBlockId = (blocks, type) => {
  const used = new Set(blocks.map(block => block.id));
  let number = blocks.length + 1;
  while (used.has(`${type}_${number}`)) number += 1;
  return `${type}_${number}`;
};

const DEFAULTS = {
  message: () => ({ text: '', next: '' }),
  menu: () => ({
    text: '',
    options: [{ title: '', next: '' }],
    error_text: '',
    failed_next: '',
    timeout_next: '',
  }),
  question: () => ({
    text: '',
    answer_type: 'text',
    save_to: '',
    error_text: '',
    next: '',
    failed_next: '',
    timeout_next: '',
  }),
  condition: () => ({
    match: 'all',
    rules: [{ type: 'business_hours', operator: 'open' }],
    next: '',
    else_next: '',
  }),
  action: () => ({ actions: [{ type: 'add_label', label: '' }], next: '' }),
  wait: () => ({ amount: 1, unit: 'hours', next: '', reply_next: '' }),
  chatbot: () => ({ chatbot_id: null }),
  ai: () => ({ text: '' }),
  team: () => ({ text: '', team_id: null, user_id: null }),
  end: () => ({ text: '' }),
};

export const createBlock = (blocks, type) => ({
  id: newBlockId(blocks, type),
  type,
  ...DEFAULTS[type](),
});

// Every block id this block can go to, in screen order.
export const blockExits = block => {
  const options =
    block.type === 'menu'
      ? (block.options || []).map((option, index) => ({
          key: `option:${index}`,
          target: option.next || '',
        }))
      : [];
  const others = (BLOCK_EXITS[block.type] || []).map(key => ({
    key,
    target: block[key] || '',
  }));
  return [...options, ...others];
};

// Points `key` of the block ("next", "option:1"...) at another block. An
// empty target passes to the AI or the team.
export const setExit = (block, key, target) => {
  if (key.startsWith('option:')) {
    const index = Number(key.split(':')[1]);
    if (!block.options?.[index]) return block;
    const options = block.options.map((option, position) =>
      position === index ? { ...option, next: target } : option
    );
    return { ...block, options };
  }
  if (!(BLOCK_EXITS[block.type] || []).includes(key)) return block;
  return { ...block, [key]: target };
};

// Optional exits that stay hidden on the card while unused.
const OPTIONAL_EXITS = ['timeout_next', 'reply_next'];
export const visibleExits = block =>
  blockExits(block).filter(
    exit => exit.target || !OPTIONAL_EXITS.includes(exit.key)
  );

const clearTarget = (block, id) => {
  const copy = { ...block };
  Object.values(BLOCK_EXITS)
    .flat()
    .forEach(key => {
      if (copy[key] === id) copy[key] = '';
    });
  if (Array.isArray(copy.options)) {
    copy.options = copy.options.map(option =>
      option.next === id ? { ...option, next: '' } : option
    );
  }
  return copy;
};

// Removes the block and every exit that led to it.
export const removeBlock = (flow, id) => ({
  ...flow,
  start: flow.start === id ? null : flow.start,
  blocks: flow.blocks
    .filter(block => block.id !== id)
    .map(block => clearTarget(block, id)),
});

export const replaceBlock = (flow, block) => ({
  ...flow,
  blocks: flow.blocks.map(item => (item.id === block.id ? block : item)),
});

// A new block goes after `afterId` (or at the end). The first one starts.
export const insertBlock = (flow, block, afterId = null) => {
  const blocks = [...flow.blocks];
  const index = afterId ? blocks.findIndex(item => item.id === afterId) : -1;
  if (index >= 0) blocks.splice(index + 1, 0, block);
  else blocks.push(block);
  return { ...flow, start: flow.start || block.id, blocks };
};

export const duplicateBlock = (flow, id) => {
  const source = flow.blocks.find(block => block.id === id);
  if (!source) return flow;
  const copy = {
    ...JSON.parse(JSON.stringify(source)),
    id: newBlockId(flow.blocks, source.type),
  };
  // On the canvas the copy shows a little below and to the right.
  if (source.position) {
    copy.position = { x: source.position.x + 40, y: source.position.y + 40 };
  }
  return insertBlock(flow, copy, id);
};

export const moveBlock = (flow, id, offset) => {
  const blocks = [...flow.blocks];
  const index = blocks.findIndex(block => block.id === id);
  const target = index + offset;
  if (index < 0 || target < 0 || target >= blocks.length) return flow;
  [blocks[index], blocks[target]] = [blocks[target], blocks[index]];
  return { ...flow, blocks };
};

// { block_id => [messages] } and the problems of the whole flow under "".
export const problemsByBlock = problems =>
  (problems || []).reduce((result, problem) => {
    const key = problem.block_id || '';
    return { ...result, [key]: [...(result[key] || []), problem.message] };
  }, {});

// Answer types a field can keep. Unknown fields keep nothing.
export const answersForField = (field, attributeTypes = {}) => {
  if (!field) return null;
  if (CONTACT_FIELD_ANSWERS[field]) return CONTACT_FIELD_ANSWERS[field];
  const type = attributeTypes[field];
  return type ? ATTRIBUTE_ANSWERS[type] || [] : [];
};

// "contact.custom.city" => "text", from the attribute list of the store.
export const attributeTypes = attributes =>
  (attributes || []).reduce((result, attribute) => {
    const model =
      attribute.attribute_model === 'contact_attribute'
        ? 'contact'
        : 'conversation';
    return {
      ...result,
      [`${model}.custom.${attribute.attribute_key}`]:
        attribute.attribute_display_type,
    };
  }, {});

export const waitSeconds = block =>
  (Number(block.amount) || 0) * (WAIT_UNIT_SECONDS[block.unit] || 0);

// Numbers typed in an input: '' stays empty, anything else an integer.
export const toInteger = value => {
  if (value === '' || value === null || value === undefined) return null;
  const number = parseInt(value, 10);
  return Number.isNaN(number) ? null : number;
};

// The flow as the API wants it: empty exits and optional numbers removed.
export const cleanFlow = flow => {
  const blocks = flow.blocks.map(block => {
    const copy = {};
    Object.entries(block).forEach(([key, value]) => {
      if (value === '' || value === null || value === undefined) return;
      copy[key] = value;
    });
    if (Array.isArray(copy.options)) {
      copy.options = copy.options.map(option =>
        option.next ? option : { title: option.title }
      );
    }
    return copy;
  });
  return { triggers: flow.triggers, start: flow.start, blocks };
};

export const MINUTE_UNITS = { minutes: 1, hours: 60, days: 1440 };

// 1380 => { amount: 23, unit: 'hours' }, for the "time to answer" boxes.
export const splitMinutes = minutes => {
  if (!minutes) return { amount: '', unit: 'hours' };
  if (minutes % MINUTE_UNITS.days === 0) {
    return { amount: minutes / MINUTE_UNITS.days, unit: 'days' };
  }
  if (minutes % MINUTE_UNITS.hours === 0) {
    return { amount: minutes / MINUTE_UNITS.hours, unit: 'hours' };
  }
  return { amount: minutes, unit: 'minutes' };
};
