// Blocks of the visual Flow editor and how each one becomes a Flow JSON
// component. Static Flows only (navigate / complete): no endpoint, no dynamic
// data. Limits come from Meta's Flow JSON components reference.

export const FLOW_JSON_VERSION = '7.3';

// Field blocks collect an answer (they have a `name`); the others only show.
export const BLOCK_TYPES = [
  { type: 'heading', icon: 'i-lucide-heading', field: false },
  { type: 'text', icon: 'i-lucide-text', field: false },
  { type: 'image', icon: 'i-lucide-image', field: false },
  { type: 'shortText', icon: 'i-lucide-text-cursor-input', field: true },
  { type: 'longText', icon: 'i-lucide-align-left', field: true },
  { type: 'email', icon: 'i-lucide-at-sign', field: true },
  { type: 'phone', icon: 'i-lucide-phone', field: true },
  { type: 'number', icon: 'i-lucide-hash', field: true },
  { type: 'date', icon: 'i-lucide-calendar', field: true },
  { type: 'singleChoice', icon: 'i-lucide-circle-dot', field: true },
  { type: 'multiChoice', icon: 'i-lucide-list-checks', field: true },
  { type: 'optIn', icon: 'i-lucide-square-check', field: true },
];

export const CHOICE_TYPES = ['singleChoice', 'multiChoice'];

// TextInput input-type of each text block.
export const INPUT_TYPES = {
  shortText: 'text',
  email: 'email',
  phone: 'phone',
  number: 'number',
};

export const blockInfo = type => BLOCK_TYPES.find(item => item.type === type);
export const isFieldBlock = block => Boolean(blockInfo(block?.type)?.field);
export const hasHelper = block => isFieldBlock(block) && block.type !== 'optIn';

let sequence = 0;
// Key for v-for and drag and drop only; never goes to the Flow JSON.
export const newKey = () => {
  sequence += 1;
  return `k${Date.now().toString(36)}${sequence}`;
};

export const newOption = title => ({ key: newKey(), id: '', title });

export const newBlock = (type, texts = {}) => {
  const block = { key: newKey(), type };
  if (type === 'heading' || type === 'text') block.text = texts.text || '';
  if (type === 'image') {
    block.src = '';
    block.altText = '';
    block.height = 200;
  }
  if (isFieldBlock(block)) {
    block.label = texts.label || '';
    block.required = type !== 'optIn';
    block.name = '';
    if (hasHelper(block)) block.helper = '';
  }
  if (CHOICE_TYPES.includes(type)) {
    block.options = (texts.options || ['', '']).map(newOption);
  }
  return block;
};

export const newScreen = (texts = {}) => ({
  key: newKey(),
  id: '',
  title: texts.title || '',
  footerLabel: texts.footerLabel || '',
  blocks: texts.blocks || [],
});

export const newFlowModel = texts => ({ screens: [newScreen(texts)] });
