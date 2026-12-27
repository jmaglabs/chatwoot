const PROVIDER_NAMES = {
  openai: 'OpenAI',
  anthropic: 'Anthropic',
  gemini: 'Gemini',
  // Web search services (Configurações da IA > Integrações de pesquisa na web).
  tavily: 'Tavily',
  firecrawl: 'Firecrawl',
  brave: 'Brave Search',
  exa: 'Exa',
  serpapi: 'SerpAPI',
  serper: 'Serper.dev',
  // Voice services (Integrações > Voz).
  elevenlabs: 'ElevenLabs',
  inworld: 'Inworld',
  deepgram: 'Deepgram',
  openrouter: 'OpenRouter',
};

// A new web search service: its name above, a class in app/services/crm/ai/web_search
// and a line in Crm::Ai::WebSearch::PROVIDERS. The screen lists what the API sends.
export const WEB_SEARCH_PROVIDERS = [
  'tavily',
  'firecrawl',
  'brave',
  'exa',
  'serpapi',
  'serper',
];

export const providerName = id => PROVIDER_NAMES[id] || id || '';

// An AI provider of provider_status that can run now: its key is saved and, for
// OpenRouter (one key for everything, with an on/off switch), turned on.
export const providerReady = item =>
  Boolean(item?.key_present) && item.enabled !== false;

// Chosen instead of a provider: the first of the list "IA principal e reservas"
// (settings.ai_chain), with the model of that list.
export const ACCOUNT_AI = 'account';

// The items of settings.ai_chain that can run now, in order: a key turned off is
// left out (as Crm::Ai::AccountChain.providers).
export const usableChain = (chain, providers) =>
  (chain || []).filter(item =>
    (providers || []).some(
      provider =>
        provider.id === item.provider &&
        (provider.keys || []).some(
          key => key.id === item.key_id && key.enabled !== false
        )
    )
  );

// What an agent or a router can choose, from the CRM AI settings endpoint: the
// main AI of the account, then the providers. null while it loads.
export const choiceProviders = data => {
  if (!data?.provider_status) return null;
  const providers = data.provider_status.providers || [];
  if (!data.account_ai) return providers;
  const main = data.settings?.ai_chain?.[0] || null;
  return [
    {
      id: ACCOUNT_AI,
      main,
      models: [],
      key_present: Boolean(data.account_ai.ready),
    },
    ...providers,
  ];
};

// With a main AI, a choice whose own key is gone still answers.
export const choiceReady = (providers, id) =>
  (providers || []).some(
    item => [id, ACCOUNT_AI].includes(item.id) && providerReady(item)
  );

// The provider and model that answer for a choice.
export const resolvedChoice = (choice, providers) => {
  if (choice.provider !== ACCOUNT_AI) return choice;
  const main = (providers || []).find(item => item.id === ACCOUNT_AI)?.main;
  return { ...choice, provider: main?.provider, model: main?.model };
};

export const choiceName = (t, id) =>
  id === ACCOUNT_AI ? t('CRM_AI.CHOICE.ACCOUNT') : providerName(id);

// The key whoever chose the provider uses, when it has several: the first one in
// the list of the account, else the first one saved (as AccountProvider.key_for).
export const ownKeyId = (provider, chain) => {
  const usable = (provider.keys || []).filter(key => key.enabled !== false);
  const listed = (chain || []).find(
    item =>
      item.provider === provider.id &&
      usable.some(key => key.id === item.key_id)
  );
  return listed?.key_id ?? (usable[0] || provider.keys?.[0])?.id;
};

// "Produção (••••1234)" or "••••1234".
export const keyLabel = key =>
  key.name ? `${key.name} (••••${key.key_hint})` : `••••${key.key_hint}`;

// Tabs of Configurações da IA, in the address as ?tab=. The first one opens
// when the address has no tab or an unknown one.
export const AI_SETTINGS_TABS = ['general', 'agents', 'team', 'web', 'voice'];
export const aiSettingsTab = query =>
  AI_SETTINGS_TABS.includes(query?.tab) ? query.tab : AI_SETTINGS_TABS[0];

// Money helpers. The funnels and goals screens use the ones in reais; the cost and
// the limit of the AI are in US dollars (formatUsd, parseUsdToCents). The API speaks cents.

// "150", "150,5", "1.234,56" or "1234.56" -> cents. Empty -> null; invalid -> NaN.
export const parseMoneyToCents = value => {
  const text = String(value ?? '')
    .replace(/\s|R\$/g, '')
    .trim();
  if (!text) return null;

  let normalized = text;
  if (text.includes(',')) {
    normalized = text.replace(/\./g, '').replace(',', '.');
  } else if ((text.match(/\./g) || []).length > 1) {
    normalized = text.replace(/\./g, '');
  }
  if (!/^\d+(\.\d{1,2})?$/.test(normalized)) return NaN;
  return Math.round(Number(normalized) * 100);
};

const decimalSeparator = locale => {
  const part = new Intl.NumberFormat(locale)
    .formatToParts(1.1)
    .find(item => item.type === 'decimal');
  return part ? part.value : '.';
};

export const localeTag = locale => String(locale || 'en').replace('_', '-');

// cents -> "150,00" (pt-BR) / "150.00" (en) for the budget input.
export const centsToInput = (cents, locale) => {
  if (cents === null || cents === undefined || cents === '') return '';
  return (Number(cents) / 100)
    .toFixed(2)
    .replace('.', decimalSeparator(localeTag(locale)));
};

export const formatCents = (cents, locale) =>
  new Intl.NumberFormat(localeTag(locale), {
    style: 'currency',
    currency: 'BRL',
  }).format(Number(cents || 0) / 100);

// "US$ 25" or "$25.00" -> 2500. An amount in reais is invalid here (NaN).
export const parseUsdToCents = value => {
  const text = String(value ?? '');
  if (/R\$/i.test(text)) return NaN;
  return parseMoneyToCents(text.replace(/US\$|\$/gi, ''));
};

// 1.59 cents -> "US$ 0,0159" (pt-BR). AI calls cost fractions of a cent, so amounts
// below one dollar show up to 4 decimals.
export const formatUsd = (cents, locale) => {
  const amount = Number(cents || 0) / 100;
  return new Intl.NumberFormat(localeTag(locale), {
    style: 'currency',
    currency: 'USD',
    minimumFractionDigits: 2,
    maximumFractionDigits: amount < 1 ? 4 : 2,
  }).format(amount);
};

// Progress bar colour: amber from the alert threshold, red at 100%.
export const usageLevel = (percent, threshold) => {
  if (percent === null || percent === undefined) return 'none';
  if (percent >= 100) return 'over';
  if (percent >= threshold) return 'alert';
  return 'ok';
};

// Label of an AI error code (usage rows and the connection test). Literal keys
// (no dynamic i18n keys); unknown codes show as they come.
export const aiErrorLabel = (t, code) => {
  if (!code) return '';
  const labels = {
    rate_limited: () => t('CRM_AI.USAGE.ERROR_CODE.RATE_LIMITED'),
    unauthorized: () => t('CRM_AI.USAGE.ERROR_CODE.UNAUTHORIZED'),
    payment_required: () => t('CRM_AI.USAGE.ERROR_CODE.PAYMENT_REQUIRED'),
    context_too_long: () => t('CRM_AI.USAGE.ERROR_CODE.CONTEXT_TOO_LONG'),
    content_filtered: () => t('CRM_AI.USAGE.ERROR_CODE.CONTENT_FILTERED'),
    provider_unavailable: () =>
      t('CRM_AI.USAGE.ERROR_CODE.PROVIDER_UNAVAILABLE'),
    bad_request: () => t('CRM_AI.USAGE.ERROR_CODE.BAD_REQUEST'),
    model_not_found: () => t('CRM_AI.USAGE.ERROR_CODE.MODEL_NOT_FOUND'),
    configuration: () => t('CRM_AI.USAGE.ERROR_CODE.CONFIGURATION'),
    timeout: () => t('CRM_AI.USAGE.ERROR_CODE.TIMEOUT'),
    connection_failed: () => t('CRM_AI.USAGE.ERROR_CODE.CONNECTION_FAILED'),
    provider_error: () => t('CRM_AI.USAGE.ERROR_CODE.PROVIDER_ERROR'),
    empty_reply: () => t('CRM_AI.USAGE.ERROR_CODE.EMPTY_REPLY'),
    internal: () => t('CRM_AI.USAGE.ERROR_CODE.INTERNAL'),
    provider_missing: () => t('CRM_AI.USAGE.ERROR_CODE.PROVIDER_MISSING'),
    disabled: () => t('CRM_AI.USAGE.ERROR_CODE.DISABLED'),
    endpoint_blocked: () => t('CRM_AI.USAGE.ERROR_CODE.ENDPOINT_BLOCKED'),
    no_budget: () => t('CRM_AI.USAGE.ERROR_CODE.NO_BUDGET'),
    over_budget: () => t('CRM_AI.USAGE.ERROR_CODE.OVER_BUDGET'),
  };
  return labels[code]?.() || t('CRM_AI.USAGE.ERROR_CODE.OTHER', { code });
};

// Label of an error code of a voice service (connection test, voices, sample and
// usage rows, where it comes as voice_<code>).
export const voiceErrorLabel = (t, code) => {
  if (!code) return '';
  const plain = String(code).replace(/^voice_/, '');
  const labels = {
    no_key: () => t('CRM_AI.VOICE.ERRORS.NO_KEY'),
    invalid_key: () => t('CRM_AI.VOICE.ERRORS.INVALID_KEY'),
    no_credits: () => t('CRM_AI.VOICE.ERRORS.NO_CREDITS'),
    rate_limited: () => t('CRM_AI.VOICE.ERRORS.RATE_LIMITED'),
    timeout: () => t('CRM_AI.VOICE.ERRORS.TIMEOUT'),
    unavailable: () => t('CRM_AI.VOICE.ERRORS.UNAVAILABLE'),
    bad_answer: () => t('CRM_AI.VOICE.ERRORS.BAD_ANSWER'),
    audio_format: () => t('CRM_AI.VOICE.ERRORS.AUDIO_FORMAT'),
    invalid: () => t('CRM_AI.VOICE.ERRORS.VOICE_INVALID'),
  };
  return labels[plain]?.() || aiErrorLabel(t, code);
};

// Label of a web search error code (connection test, usage rows and run steps).
export const webSearchErrorLabel = (t, code) => {
  if (!code) return '';
  const labels = {
    no_key: () => t('CRM_AI.WEB_SEARCH.ERRORS.NO_KEY'),
    invalid_key: () => t('CRM_AI.WEB_SEARCH.ERRORS.INVALID_KEY'),
    no_credits: () => t('CRM_AI.WEB_SEARCH.ERRORS.NO_CREDITS'),
    rate_limited: () => t('CRM_AI.WEB_SEARCH.ERRORS.RATE_LIMITED'),
    timeout: () => t('CRM_AI.WEB_SEARCH.ERRORS.TIMEOUT'),
    unavailable: () => t('CRM_AI.WEB_SEARCH.ERRORS.UNAVAILABLE'),
    bad_answer: () => t('CRM_AI.WEB_SEARCH.ERRORS.BAD_ANSWER'),
    no_page: () => t('CRM_AI.WEB_SEARCH.ERRORS.NO_PAGE'),
    unsupported: () => t('CRM_AI.WEB_SEARCH.ERRORS.UNSUPPORTED'),
    monthly_limit: () => t('CRM_AI.WEB_SEARCH.ERRORS.MONTHLY_LIMIT'),
  };
  return labels[code]?.() || t('CRM_AI.USAGE.ERROR_CODE.OTHER', { code });
};

// "27/12/2026", or with the time; '' without a date.
export const formatKeyDate = (value, locale, withTime = false) => {
  const date = new Date(value || NaN);
  if (Number.isNaN(date.getTime())) return '';
  return new Intl.DateTimeFormat(localeTag(locale), {
    dateStyle: 'short',
    ...(withTime && { timeStyle: 'short' }),
  }).format(date);
};
