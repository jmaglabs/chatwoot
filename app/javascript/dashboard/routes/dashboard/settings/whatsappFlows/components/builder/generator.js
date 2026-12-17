import {
  CHOICE_TYPES,
  FLOW_JSON_VERSION,
  INPUT_TYPES,
  isFieldBlock,
} from './blocks';

// Turns the editor model into a static Flow JSON: one SingleColumnLayout per
// page, a Footer that goes to the next page (navigate) and, on the last page,
// ends the Flow (complete) sending every answer. Answers of earlier pages are
// read with ${screen.<ID>.form.<name>} (Flow JSON 4.0+), so no screen data is
// declared and no endpoint is needed.

const MAX_NAME_LENGTH = 40;
const SCREEN_ID_PATTERN = /^[A-Z_]+$/;
const NAME_PATTERN = /^[a-z][a-z0-9_]*$/;

// "Seu e-mail" -> "seu_e_mail". Accents go, anything else becomes "_".
export const slugify = (text, fallback) => {
  const slug = String(text || '')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '_')
    .replace(/^_+|_+$/g, '')
    .slice(0, MAX_NAME_LENGTH)
    .replace(/_+$/g, '');
  if (!slug) return fallback;
  return /^[a-z]/.test(slug) ? slug : `${fallback}_${slug}`.slice(0, 40);
};

const uniqueName = (base, used) => {
  let name = base;
  let counter = 2;
  while (used.has(name)) {
    name = `${base}_${counter}`;
    counter += 1;
  }
  used.add(name);
  return name;
};

// TELA_A, TELA_B ... TELA_Z, TELA_AA (Meta: letters and "_" only).
const letters = index => {
  let value = index;
  let text = '';
  do {
    text = String.fromCharCode(65 + (value % 26)) + text;
    value = Math.floor(value / 26) - 1;
  } while (value >= 0);
  return text;
};

// Gives a name to fields, option ids and screen ids that have none yet (new
// blocks). Names already saved are kept, so the answers keep their keys and
// the contact mapping keeps working. Changes the model in place.
export const assignIdentifiers = model => {
  const usedNames = new Set();
  const usedScreens = new Set();
  const screens = model.screens || [];
  screens.forEach(screen => {
    if (SCREEN_ID_PATTERN.test(screen.id || '') && screen.id !== 'SUCCESS') {
      if (!usedScreens.has(screen.id)) usedScreens.add(screen.id);
      else screen.id = '';
    } else {
      screen.id = '';
    }
    screen.blocks.forEach(block => {
      if (!isFieldBlock(block)) return;
      if (NAME_PATTERN.test(block.name || '') && !usedNames.has(block.name)) {
        usedNames.add(block.name);
      } else {
        block.name = '';
      }
    });
  });
  let next = 0;
  screens.forEach(screen => {
    while (!screen.id) {
      const candidate = `TELA_${letters(next)}`;
      next += 1;
      if (!usedScreens.has(candidate)) {
        usedScreens.add(candidate);
        screen.id = candidate;
      }
    }
    screen.blocks.forEach(block => {
      if (!isFieldBlock(block)) return;
      if (!block.name) {
        block.name = uniqueName(slugify(block.label, 'campo'), usedNames);
      }
      if (CHOICE_TYPES.includes(block.type)) {
        const usedIds = new Set(
          block.options.map(option => option.id).filter(Boolean)
        );
        block.options.forEach(option => {
          if (!option.id) {
            option.id = uniqueName(slugify(option.title, 'opcao'), usedIds);
          }
        });
      }
    });
  });
  return model;
};

const optional = (key, value) => (value ? { [key]: value } : {});

const fieldBase = block => ({
  name: block.name,
  label: block.label,
  ...(block.required ? { required: true } : {}),
});

const COMPONENTS = {
  heading: block => ({
    type: block.variant || 'TextHeading',
    text: block.text,
  }),
  text: block => ({ type: block.variant || 'TextBody', text: block.text }),
  image: block => ({
    type: 'Image',
    src: block.src,
    ...optional('height', Number(block.height) || 0),
    'scale-type': 'contain',
    ...optional('alt-text', block.altText),
  }),
  shortText: block => ({
    type: 'TextInput',
    ...fieldBase(block),
    'input-type': INPUT_TYPES[block.type],
    ...optional('helper-text', block.helper),
  }),
  longText: block => ({
    type: 'TextArea',
    ...fieldBase(block),
    ...optional('helper-text', block.helper),
  }),
  date: block => ({
    type: 'DatePicker',
    ...fieldBase(block),
    ...optional('helper-text', block.helper),
  }),
  singleChoice: block => ({
    type: 'RadioButtonsGroup',
    ...fieldBase(block),
    ...optional('description', block.helper),
    'data-source': block.options.map(({ id, title }) => ({ id, title })),
  }),
  multiChoice: block => ({
    type: 'CheckboxGroup',
    ...fieldBase(block),
    ...optional('description', block.helper),
    'data-source': block.options.map(({ id, title }) => ({ id, title })),
  }),
  optIn: block => ({ type: 'OptIn', ...fieldBase(block) }),
};
COMPONENTS.email = COMPONENTS.shortText;
COMPONENTS.phone = COMPONENTS.shortText;
COMPONENTS.number = COMPONENTS.shortText;

export const componentFor = block => COMPONENTS[block.type](block);

// Every answer of the Flow, by field name, for the complete action.
const completePayload = (screens, lastIndex) =>
  screens.reduce((payload, screen, index) => {
    screen.blocks.filter(isFieldBlock).forEach(block => {
      payload[block.name] =
        index === lastIndex
          ? `\${form.${block.name}}`
          : `\${screen.${screen.id}.form.${block.name}}`;
    });
    return payload;
  }, {});

const footerFor = (screens, index) => {
  const isLast = index === screens.length - 1;
  const action = isLast
    ? { name: 'complete', payload: completePayload(screens, index) }
    : {
        name: 'navigate',
        next: { type: 'screen', name: screens[index + 1].id },
        payload: {},
      };
  return {
    type: 'Footer',
    label: screens[index].footerLabel,
    'on-click-action': action,
  };
};

const cloneModel = model => JSON.parse(JSON.stringify(model));

// Flow JSON object for the model (the model itself is not changed).
export const generateFlowJson = model => {
  const { screens } = assignIdentifiers(cloneModel(model));
  return {
    version: FLOW_JSON_VERSION,
    screens: screens.map((screen, index) => ({
      id: screen.id,
      title: screen.title,
      ...(index === screens.length - 1
        ? { terminal: true, success: true }
        : {}),
      layout: {
        type: 'SingleColumnLayout',
        children: [
          ...screen.blocks.map(componentFor),
          footerFor(screens, index),
        ],
      },
    })),
  };
};

export const generateFlowJsonText = model =>
  JSON.stringify(generateFlowJson(model), null, 2);
