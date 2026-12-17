import { INPUT_TYPES, isFieldBlock, newKey, newOption } from './blocks';

// Reads a Flow JSON back into the editor model. Only Flows the editor can
// write again without losing anything are accepted: static (no endpoint), one
// page after the other, components and properties the editor knows. Anything
// else returns { model: null, reason } and the Flow opens in the advanced
// (JSON) mode.

export class UnsupportedFlow extends Error {
  constructor(reason) {
    super(reason);
    this.reason = reason;
  }
}

const fail = reason => {
  throw new UnsupportedFlow(reason);
};

const isObject = value =>
  value !== null && typeof value === 'object' && !Array.isArray(value);

// Static text only: "${data.x}" and `expressions` need the advanced mode.
const staticText = (value, { optional = false } = {}) => {
  if (value === undefined && optional) return '';
  if (typeof value !== 'string') fail('dynamic');
  if (value.trim().startsWith('${') || value.trim().startsWith('`')) {
    fail('dynamic');
  }
  return value;
};

const onlyKeys = (node, allowed) => {
  Object.keys(node).forEach(key => {
    if (!allowed.includes(key)) fail('property');
  });
};

const requiredFlag = value => {
  if (value === undefined) return false;
  if (typeof value !== 'boolean') fail('dynamic');
  return value;
};

const FIELD_KEYS = ['type', 'name', 'label', 'required'];

const fieldBlock = (node, type, extra = {}) => {
  if (typeof node.name !== 'string' || !node.name) fail('property');
  return {
    key: newKey(),
    type,
    name: node.name,
    label: staticText(node.label),
    required: requiredFlag(node.required),
    ...extra,
  };
};

const options = node => {
  const source = node['data-source'];
  if (!Array.isArray(source)) fail('dynamic');
  return source.map(item => {
    if (!isObject(item)) fail('property');
    onlyKeys(item, ['id', 'title']);
    if (typeof item.id !== 'string' || !item.id) fail('property');
    return { ...newOption(staticText(item.title)), id: item.id };
  });
};

const READERS = {
  TextHeading: node => {
    onlyKeys(node, ['type', 'text']);
    return { key: newKey(), type: 'heading', text: staticText(node.text) };
  },
  TextSubheading: node => ({
    ...READERS.TextHeading({ ...node, type: 'TextHeading' }),
    variant: 'TextSubheading',
  }),
  TextBody: node => {
    onlyKeys(node, ['type', 'text']);
    return { key: newKey(), type: 'text', text: staticText(node.text) };
  },
  TextCaption: node => ({
    ...READERS.TextBody({ ...node, type: 'TextBody' }),
    variant: 'TextCaption',
  }),
  Image: node => {
    onlyKeys(node, ['type', 'src', 'height', 'scale-type', 'alt-text']);
    if (node['scale-type'] && node['scale-type'] !== 'contain') {
      fail('property');
    }
    if (node.height !== undefined && !Number.isInteger(node.height)) {
      fail('dynamic');
    }
    return {
      key: newKey(),
      type: 'image',
      src: staticText(node.src),
      height: node.height || 0,
      altText: staticText(node['alt-text'], { optional: true }),
    };
  },
  TextInput: node => {
    onlyKeys(node, [...FIELD_KEYS, 'input-type', 'helper-text']);
    const inputType = node['input-type'] || 'text';
    const type = Object.keys(INPUT_TYPES).find(
      key => INPUT_TYPES[key] === inputType
    );
    if (!type) fail('property');
    return fieldBlock(node, type, {
      helper: staticText(node['helper-text'], { optional: true }),
    });
  },
  TextArea: node => {
    onlyKeys(node, [...FIELD_KEYS, 'helper-text']);
    return fieldBlock(node, 'longText', {
      helper: staticText(node['helper-text'], { optional: true }),
    });
  },
  DatePicker: node => {
    onlyKeys(node, [...FIELD_KEYS, 'helper-text']);
    return fieldBlock(node, 'date', {
      helper: staticText(node['helper-text'], { optional: true }),
    });
  },
  RadioButtonsGroup: node => {
    onlyKeys(node, [...FIELD_KEYS, 'description', 'data-source']);
    return fieldBlock(node, 'singleChoice', {
      helper: staticText(node.description, { optional: true }),
      options: options(node),
    });
  },
  CheckboxGroup: node => {
    onlyKeys(node, [...FIELD_KEYS, 'description', 'data-source']);
    return fieldBlock(node, 'multiChoice', {
      helper: staticText(node.description, { optional: true }),
      options: options(node),
    });
  },
  OptIn: node => {
    onlyKeys(node, FIELD_KEYS);
    return fieldBlock(node, 'optIn');
  },
};

// Components of the page, without the Footer. A single Form around them is
// accepted (older Flow JSON versions need it).
const pageChildren = layout => {
  if (!isObject(layout) || layout.type !== 'SingleColumnLayout') {
    fail('layout');
  }
  onlyKeys(layout, ['type', 'children']);
  let children = Array.isArray(layout.children) ? layout.children : [];
  const form = children.find(child => child?.type === 'Form');
  if (form) {
    onlyKeys(form, ['type', 'name', 'children']);
    const others = children.filter(child => child !== form);
    if (others.some(child => child?.type !== 'Footer')) fail('layout');
    const formChildren = Array.isArray(form.children) ? form.children : [];
    children = [...formChildren, ...others];
  }
  const footers = children.filter(child => child?.type === 'Footer');
  if (footers.length !== 1) fail('footer');
  return {
    components: children.filter(child => child?.type !== 'Footer'),
    footer: footers[0],
  };
};

const readFooter = footer => {
  onlyKeys(footer, ['type', 'label', 'on-click-action']);
  const action = footer['on-click-action'];
  if (!isObject(action)) fail('footer');
  return { label: staticText(footer.label), action };
};

const readScreen = screen => {
  if (!isObject(screen) || typeof screen.id !== 'string') fail('layout');
  onlyKeys(screen, ['id', 'title', 'terminal', 'success', 'data', 'layout']);
  if (screen.data !== undefined && Object.keys(screen.data || {}).length) {
    fail('dynamic');
  }
  if (screen.success === false) fail('property');
  const { components, footer } = pageChildren(screen.layout);
  const blocks = components.map(node => {
    const reader = isObject(node) ? READERS[node.type] : null;
    if (!reader) fail('component');
    return reader(node);
  });
  const { label, action } = readFooter(footer);
  return {
    screen: {
      key: newKey(),
      id: screen.id,
      title: staticText(screen.title, { optional: true }),
      footerLabel: label,
      blocks,
    },
    terminal: screen.terminal === true,
    action,
  };
};

const FORM_REFERENCE =
  /^\$\{(?:form|screen\.([A-Za-z_]+)\.form)\.([A-Za-z0-9_]+)\}$/;

// The last page must send every answer under its own field name, as the
// editor does; other payloads would change what the webhook receives.
const checkCompletePayload = (payload, fieldNames) => {
  if (payload === undefined) return;
  if (!isObject(payload)) fail('footer');
  Object.entries(payload).forEach(([key, value]) => {
    const match = typeof value === 'string' && value.match(FORM_REFERENCE);
    if (!match || match[2] !== key || !fieldNames.has(key)) fail('payload');
  });
};

// Pages in the order the Footers follow them.
const orderPages = read => {
  const byId = Object.fromEntries(read.map(item => [item.screen.id, item]));
  if (Object.keys(byId).length !== read.length) fail('layout');
  const targets = new Set();
  read.forEach(item => {
    const { action } = item;
    if (action.name === 'navigate') {
      onlyKeys(action, ['name', 'next', 'payload']);
      if (action.next?.type !== 'screen' || !byId[action.next?.name]) {
        fail('navigation');
      }
      if (action.payload && Object.keys(action.payload).length) {
        fail('payload');
      }
      if (item.terminal) fail('navigation');
      targets.add(action.next.name);
    } else if (action.name === 'complete') {
      onlyKeys(action, ['name', 'payload']);
      if (!item.terminal) fail('navigation');
    } else {
      fail('navigation');
    }
  });
  const entries = read.filter(item => !targets.has(item.screen.id));
  if (entries.length !== 1) fail('navigation');
  const ordered = [];
  let current = entries[0];
  while (current) {
    if (ordered.includes(current)) fail('navigation');
    ordered.push(current);
    current =
      current.action.name === 'navigate'
        ? byId[current.action.next.name]
        : null;
  }
  if (ordered.length !== read.length) fail('navigation');
  return ordered;
};

export const importFlowJson = input => {
  try {
    const json = typeof input === 'string' ? JSON.parse(input) : input;
    if (!isObject(json)) fail('layout');
    ['routing_model', 'data_api_version', 'data_channel_uri'].forEach(key => {
      if (json[key] !== undefined) fail('endpoint');
    });
    onlyKeys(json, ['version', 'screens']);
    if (!Array.isArray(json.screens) || !json.screens.length) fail('layout');

    const ordered = orderPages(json.screens.map(readScreen));
    const fieldNames = new Set();
    ordered.forEach(({ screen }) => {
      screen.blocks.filter(isFieldBlock).forEach(block => {
        if (fieldNames.has(block.name)) fail('property');
        fieldNames.add(block.name);
      });
    });
    checkCompletePayload(
      ordered[ordered.length - 1].action.payload,
      fieldNames
    );
    return {
      model: { screens: ordered.map(item => item.screen) },
      reason: null,
    };
  } catch (error) {
    if (error instanceof UnsupportedFlow) {
      return { model: null, reason: error.reason };
    }
    return { model: null, reason: 'invalid' };
  }
};
