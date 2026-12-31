import { normalizeText } from './helpers';

// Which pieces of the Cérebro have to do with each other, worked out in the
// browser with no AI: pieces that came from the same file, and pieces that
// share uncommon words (TF-IDF and cosine). Only the closest ones are linked,
// so the drawing stays readable.

const STOPWORDS = new Set(
  (
    'que com por para uma uns umas dos das nos nas aos seu sua seus suas ' +
    'ser sao esta este esse essa isso isto como mais mas nao sim tem ter ' +
    'foi era pode podem deve quando onde qual quais quem porque tambem ' +
    'muito muita cada todo toda todos todas entre sobre ate sem ela ele ' +
    'elas eles voce voces nosso nossa caso seja sera estao pelo pela ' +
    'pelos pelas apos antes depois ainda apenas assim desde outro outra ' +
    'outros outras mesmo mesma fazer feito the and for with that this ' +
    'are was were you your our their its from has have had can may will ' +
    'not but all any each when where which who why how also more most ' +
    'than then them they there here into about over only other some such ' +
    'what been being does did'
  ).split(' ')
);

const TEXT_LIMIT = 2000;
const TITLE_WEIGHT = 3;
// Under this, two pieces are not about the same thing.
const MIN_SIMILARITY = 0.14;
const LINKS_PER_ITEM = 3;
const LINKS_PER_PIECE = 0.9;

const words = text =>
  normalizeText(text)
    .split(/[^a-z0-9]+/)
    .filter(word => word.length > 2 && !STOPWORDS.has(word))
    // A plural counts as the same word.
    .map(word => (word.length > 4 ? word.replace(/s$/, '') : word));

const termsOf = item => {
  const terms = new Map();
  const add = (word, weight) =>
    terms.set(word, (terms.get(word) || 0) + weight);
  words(item.title || '').forEach(word => add(word, TITLE_WEIGHT));
  words((item.content || '').slice(0, TEXT_LIMIT)).forEach(word =>
    add(word, 1)
  );
  return terms;
};

const pairKey = (a, b) => (a < b ? `${a}:${b}` : `${b}:${a}`);

const similarPairs = items => {
  const total = items.length;
  const terms = items.map(termsOf);
  const holders = new Map();
  terms.forEach((map, index) => {
    map.forEach((count, word) => {
      if (!holders.has(word)) holders.set(word, []);
      holders.get(word).push(index);
    });
  });
  // A word in much of the Cérebro (the name of the business) tells nothing.
  const tooCommon = Math.max(3, total * 0.35);
  const weights = terms.map(map => {
    const vector = new Map();
    let length = 0;
    map.forEach((count, word) => {
      const found = holders.get(word).length;
      if (found > tooCommon) return;
      const value = (1 + Math.log(count)) * Math.log(1 + total / found);
      vector.set(word, value);
      length += value * value;
    });
    length = Math.sqrt(length) || 1;
    vector.forEach((value, word) => vector.set(word, value / length));
    return vector;
  });

  const pairs = new Map();
  weights.forEach((vector, a) => {
    vector.forEach((value, word) => {
      holders.get(word).forEach(b => {
        if (b <= a) return;
        const key = pairKey(a, b);
        const pair = pairs.get(key) || { a, b, strength: 0, shared: 0 };
        pair.strength += value * weights[b].get(word);
        pair.shared += 1;
        pairs.set(key, pair);
      });
    });
  });
  // One word in common is a coincidence.
  return [...pairs.values()].filter(
    pair => pair.shared > 1 && pair.strength >= MIN_SIMILARITY
  );
};

// items: [{ title, content, source }]. Returns [{ a, b, strength }] with the
// positions of the two pieces.
export const relateItems = items => {
  const links = new Map();
  const degree = items.map(() => 0);
  const add = (a, b, strength) => {
    const key = pairKey(a, b);
    if (links.has(key)) return;
    links.set(key, { a, b, strength });
    degree[a] += 1;
    degree[b] += 1;
  };

  // Same file: one chain through its pieces, never all with all.
  const last = new Map();
  items.forEach((item, index) => {
    if (!item.source) return;
    if (last.has(item.source)) add(last.get(item.source), index, 1);
    last.set(item.source, index);
  });

  const limit = Math.round(items.length * LINKS_PER_PIECE);
  similarPairs(items)
    .sort((one, other) => other.strength - one.strength)
    .forEach(({ a, b, strength }) => {
      if (links.size >= limit) return;
      if (degree[a] >= LINKS_PER_ITEM || degree[b] >= LINKS_PER_ITEM) return;
      add(a, b, Math.min(1, strength));
    });

  return [...links.values()];
};

// The pieces linked to one, the closest first.
export const relatedTo = (links, index) =>
  links
    .filter(link => link.a === index || link.b === index)
    .sort((one, other) => other.strength - one.strength)
    .map(link => (link.a === index ? link.b : link.a));
