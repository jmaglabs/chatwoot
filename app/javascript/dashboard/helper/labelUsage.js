// Where a label can be used. Labels saved before this option existed (or read
// from an old cache) have no `applies_to` and keep working everywhere.
export const LABEL_USES = ['both', 'conversation', 'contact'];

export const labelUse = label => label?.applies_to || 'both';

export const isConversationLabel = label => labelUse(label) !== 'contact';

export const isContactLabel = label => labelUse(label) !== 'conversation';
