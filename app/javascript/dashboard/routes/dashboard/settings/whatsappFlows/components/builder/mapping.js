import { isFieldBlock } from './blocks';

// Where each answer of the Flow is saved on the contact ("saveTo" of a field
// block): '' (not saved), 'name', 'email', 'phone' or
// 'custom_attribute:<key>'. Stored by Chatwoot (contact_mapping), never sent
// to Meta.

export const CUSTOM_ATTRIBUTE_PREFIX = 'custom_attribute:';

// Contact fields each block type can fill. Custom attributes take any field.
const CONTACT_FIELDS = {
  name: ['shortText'],
  email: ['email', 'shortText'],
  phone: ['phone', 'shortText', 'number'],
};

export const UNIQUE_TARGETS = Object.keys(CONTACT_FIELDS);

export const contactFieldsFor = type =>
  UNIQUE_TARGETS.filter(target => CONTACT_FIELDS[target].includes(type));

const fieldBlocks = model =>
  (model?.screens || []).flatMap(screen =>
    (screen.blocks || []).filter(isFieldBlock)
  );

// { field name => target } of the fields that are saved. Run after the
// fields got their names (assignIdentifiers).
export const modelMapping = model =>
  fieldBlocks(model).reduce((mapping, block) => {
    if (block.name && block.saveTo) mapping[block.name] = block.saveTo;
    return mapping;
  }, {});

// Puts a saved contact_mapping back on the blocks of an imported Flow.
export const applyMapping = (model, mapping = {}) => {
  fieldBlocks(model).forEach(block => {
    const target = mapping[block.name];
    if (target) block.saveTo = target;
  });
  return model;
};
