// Meta's validation errors (English, technical) turned into something a
// person can act on: which page / item / field and what kind of problem. The
// original message stays available as a technical detail.

const PATH_PATTERN = /^screens\[(\d+)\](.*)$/;
const CHILD_PATTERN = /\.children\[(\d+)\]/g;
const PROPERTY_PATTERN = /^\.([a-z-]+)/i;

const KNOWN_PROPERTIES = {
  label: 'LABEL',
  text: 'TEXT',
  title: 'TITLE',
  'helper-text': 'HELPER',
  description: 'HELPER',
  'data-source': 'OPTIONS',
  src: 'IMAGE',
  'on-click-action': 'BUTTON',
  name: 'NAME',
  id: 'ID',
};

// Order matters: "exceeds the maximum number of components" is TOO_MANY,
// "exceeds the maximum length" is TOO_LONG.
const KINDS = [
  [
    'TOO_MANY',
    /too many|max(imum)? (number|count)|number of .* exceed|more than \d+ (item|component|option|screen|image)/i,
  ],
  [
    'TOO_LONG',
    /too long|exceed|max(imum)?\b.*\b(char|length|size)|characters/i,
  ],
  ['REQUIRED', /required|missing|must (have|contain|include)|empty/i],
  ['DUPLICATE', /duplicat|unique|already (used|exists)/i],
  ['INVALID', /invalid|not (a )?valid|unexpected|not allowed|not supported/i],
];

// "screens[1].layout.children[2].label" -> { page: 2, item: 3, property }.
export const parseMetaPath = path => {
  const match = PATH_PATTERN.exec(String(path || ''));
  if (!match) return null;
  const rest = match[2];
  // The innermost item, and the first property right after it.
  const child = [...rest.matchAll(CHILD_PATTERN)].at(-1);
  const tail = child ? rest.slice(child.index + child[0].length) : rest;
  const property = PROPERTY_PATTERN.exec(tail)?.[1] || '';
  return {
    page: Number(match[1]) + 1,
    item: child ? Number(child[1]) + 1 : null,
    property: KNOWN_PROPERTIES[property] || null,
  };
};

export const metaErrorKind = error => {
  const text = `${error?.error || ''} ${error?.message || ''}`;
  const found = KINDS.find(([, pattern]) => pattern.test(text));
  return found ? found[0] : 'GENERIC';
};

// { kind, page, pageTitle, item, property } of one Meta validation error.
// `screens` are the saved screens of the Flow ({ id, title }).
export const explainMetaError = (error, screens = []) => {
  const paths = (error?.pointers || []).map(p => p.path).filter(Boolean);
  const place = paths.map(parseMetaPath).find(Boolean) || null;
  return {
    kind: metaErrorKind(error),
    page: place?.page || null,
    pageTitle: place ? screens[place.page - 1]?.title || '' : '',
    item: place?.item || null,
    property: place?.property || null,
  };
};
