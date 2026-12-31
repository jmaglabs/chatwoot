// The filters of Registro de atividades live in the address (words in
// Portuguese, as on the other pages), so a link opens the same view.

// value of ?tipo= => type of the API. Avaliações has a list and an address of its own.
export const TYPES = {
  atendimento: 'service',
  ligacoes: 'calls',
  avaliacoes: 'ratings',
  vendas: 'sales',
  ia: 'ai_work',
  equipe: 'ai_team',
  redes: 'social',
  configuracoes: 'settings',
  exclusoes: 'deletions',
};
export const RATINGS = 'avaliacoes';
export const SETTINGS = 'configuracoes';
// Equipe de IA (requests and proposals) also has a list and an address of its own.
export const AI_TEAM = 'equipe';

const PERIOD_DAYS = { hoje: 1, 7: 7, 30: 30, 90: 90 };
export const PERIODS = ['hoje', '7', '30', '90', 'datas'];
const DEFAULT_PERIOD = '30';
const CUSTOM = 'datas';
const MAX_DAYS = 366;

const CHANNELS = { conversas: 'conversation', ligacoes: 'call' };
// Only what has a score, until another choice.
const DEFAULT_SCORE = 'com';
const SCORES = {
  [DEFAULT_SCORE]: 'rated',
  baixa: 'low',
  sem: 'unrated',
  todas: null,
};
export const CHANNEL_CHOICES = Object.keys(CHANNELS);
export const SCORE_CHOICES = Object.keys(SCORES);

const WHO = { pessoas: 'people', ia: 'ai', automacoes: 'automation' };
const ONE = /^(pessoa|agente)-(\d+)$/;

export const isoDay = date => {
  const pad = value => String(value).padStart(2, '0');
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`;
};

// The day so many days before today.
export const daysAgo = days => {
  const date = new Date();
  date.setDate(date.getDate() - days);
  return isoDay(date);
};

const isDay = value =>
  /^\d{4}-\d{2}-\d{2}$/.test(value || '') && !Number.isNaN(Date.parse(value));

export const periodOf = query => {
  const key = PERIODS.includes(query.periodo) ? query.periodo : DEFAULT_PERIOD;
  if (key !== CUSTOM) {
    return {
      key,
      since: daysAgo(PERIOD_DAYS[key] - 1),
      until: isoDay(new Date()),
    };
  }
  const since = isDay(query.de) ? query.de : daysAgo(PERIOD_DAYS[7] - 1);
  const until = isDay(query.ate) ? query.ate : isoDay(new Date());
  const days = (Date.parse(until) - Date.parse(since)) / 86400000;
  return { key, since, until, invalid: days < 0 || days >= MAX_DAYS };
};

export const scoreOf = query =>
  query.nota in SCORES ? query.nota : DEFAULT_SCORE;

export const typeOf = query => (TYPES[query.tipo] ? query.tipo : '');

// What is chosen in "Quem fez": '' for everyone.
export const whoOf = query =>
  WHO[query.quem] || ONE.test(query.quem || '') ? query.quem : '';

const whoParam = query => {
  const who = whoOf(query);
  const [, kind, id] = who.match(ONE) || [];
  if (kind) return `${kind === 'pessoa' ? 'user' : 'agent'}-${id}`;
  return WHO[who];
};

export const timelineParams = query => {
  const type = typeOf(query);
  const { since, until } = periodOf(query);
  const params = { since, until };
  if (type) params.type = TYPES[type];
  if (whoParam(query)) params.who = whoParam(query);
  if (type === SETTINGS) {
    if (query.busca) params.q = query.busca;
    if (query.evento) params.records = [query.evento];
  }
  return params;
};

// Who attended, in the words of the ratings. An automation rates nobody.
const handlerParams = query => {
  const [kind, id] = (whoParam(query) || '').split('-');
  if (kind === 'user') return { handled_by: 'human', handler_id: id };
  if (kind === 'agent') return { handled_by: 'ai', handler_id: id };
  if (kind === 'people') return { handled_by: 'human' };
  return kind === 'ai' ? { handled_by: 'ai' } : {};
};

export const ratingsParams = query => {
  const { since, until } = periodOf(query);
  const params = { since, until, ...handlerParams(query) };
  if (CHANNELS[query.canal]) params.channel = CHANNELS[query.canal];
  const score = SCORES[scoreOf(query)];
  if (score) params.score = score;
  params.page = Math.max(1, Number(query.pagina) || 1);
  return params;
};

// Filters of one type only: they leave the address when the type changes.
export const TYPE_FILTERS = [
  'busca',
  'evento',
  'canal',
  'nota',
  'pagina',
  'agente',
  'situacao',
];

export const changedQuery = (query, changes) => {
  const next = { ...query, ...changes };
  if ('tipo' in changes) TYPE_FILTERS.forEach(key => delete next[key]);
  if (!('pagina' in changes)) delete next.pagina;
  // An automation attends nobody, so it has no ratings.
  if (next.tipo === RATINGS && next.quem === 'automacoes') delete next.quem;
  if (next.nota === DEFAULT_SCORE) delete next.nota;
  if (next.periodo !== CUSTOM) {
    delete next.de;
    delete next.ate;
  }
  return Object.fromEntries(Object.entries(next).filter(([, value]) => value));
};

export const hasFilters = query =>
  Object.keys(changedQuery(query, {})).some(key => key !== 'tipo');

// The ratings of one day (YYYY-MM-DD), or of the usual period.
export const ratingsQuery = day =>
  day ? { periodo: CUSTOM, de: day, ate: day } : {};
