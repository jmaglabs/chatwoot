import {
  ACTIVITY_TABS,
  ROUTES,
  RUN_VIEWS,
} from 'dashboard/routes/dashboard/crm/aiAgents/helpers';
import { kindName } from 'dashboard/routes/dashboard/crm/aiAgents/backgroundRuns';

// Names, texts and links of the card "Andamento" of the Visão geral. A work is
// { key, type: 'ai' | 'import' | 'export', kind, only, name, state, done,
// total, failed }, as BackgroundWork sends it.
export const isRunning = item => item.state === 'running';

// The same names as in "Analisar período" of the Curador, where they start.
export const workName = (t, item) => {
  if (item.type !== 'ai') return item.name;
  if (item.kind === 'pending_analysis')
    return t('CRM_AI_TEAM.CURATOR.PENDING_READING.TITLE');
  if (item.kind !== 'self_learning') return kindName(t, item.kind);
  if (item.only === 'learn') return t('CRM_AI_TEAM.CURATOR.LEARN');
  if (item.only === 'evaluate') return t('CRM_AI_TEAM.CURATOR.EVALUATE');
  // The daily reading has no total.
  return item.total
    ? t('CRM_AI_TEAM.CURATOR.LEARN_AND_EVALUATE')
    : kindName(t, item.kind);
};

// The Google reviews: the other texts of the AI speak of conversations.
const REVIEW_REPLIES = 'google_review_replies';
const REVIEW_TEXTS = {
  running: (t, values) => t('INBOX.WORK.REVIEWS.RUNNING', values),
  done: (t, values) => t('INBOX.WORK.REVIEWS.DONE', values),
  stopped: (t, values) => t('INBOX.WORK.REVIEWS.STOPPED', values),
  cancelled: (t, values) => t('INBOX.WORK.REVIEWS.CANCELLED', values),
};

const COMMENT_REPLIES = 'comment_replies';
const COMMENT_TEXTS = {
  running: (t, values) => t('INBOX.WORK.COMMENTS.RUNNING', values),
  done: (t, values) => t('INBOX.WORK.COMMENTS.DONE', values),
  stopped: (t, values) => t('INBOX.WORK.COMMENTS.STOPPED', values),
  cancelled: (t, values) => t('INBOX.WORK.COMMENTS.CANCELLED', values),
};

const RUNNING_TEXTS = {
  ai: {
    ofTotal: (t, { done, total }) =>
      t('CRM_AI_TEAM.CURATOR.PROGRESS', { read: done, requested: total }),
    soFar: (t, values) => t('INBOX.WORK.READ_SO_FAR', values),
  },
  import: {
    ofTotal: (t, values) => t('INBOX.WORK.IMPORTING', values),
    soFar: (t, values) => t('INBOX.WORK.IMPORTED_SO_FAR', values),
  },
  export: {
    ofTotal: (t, values) => t('INBOX.WORK.EXPORTING', values),
    soFar: (t, values) => t('INBOX.WORK.EXPORTED_SO_FAR', values),
  },
};

// number: formats a count in the language of the screen.
export const workText = (t, item, number = String) => {
  const count = item.done || 0;
  const values = { done: number(count), total: number(item.total || 0) };
  if (item.kind === REVIEW_REPLIES) return REVIEW_TEXTS[item.state](t, values);
  if (item.kind === COMMENT_REPLIES)
    return COMMENT_TEXTS[item.state](t, values);
  if (isRunning(item)) {
    const texts = RUNNING_TEXTS[item.type];
    if (item.total) return texts.ofTotal(t, values);
    return count ? texts.soFar(t, values) : t('INBOX.WORK.RUNNING');
  }
  if (item.state === 'cancelled') return t('INBOX.WORK.CANCELLED', values);
  if (item.state === 'stopped') {
    return item.total
      ? t('INBOX.WORK.STOPPED', values)
      : t('INBOX.WORK.STOPPED_COUNT');
  }
  return item.total
    ? t('INBOX.WORK.DONE', values)
    : t('INBOX.WORK.DONE_COUNT', { count: values.done }, count);
};

// null: no total, so no bar.
export const workPercent = item =>
  item.total
    ? Math.min(100, Math.floor(((item.done || 0) / item.total) * 100))
    : null;

// The page with the result (route: accountScopedRoute). One that stopped goes
// to the row that tells why.
export const workLink = (t, item, route) => {
  const details = to => ({ to, label: t('INBOX.WORK.LINKS.DETAILS') });
  if (item.type === 'import') {
    return details(
      route('settings_data_import_show', { dataImportId: item.id })
    );
  }
  if (item.type === 'export') {
    return details(
      route('settings_data_export_show', { dataExportId: item.id })
    );
  }
  if (item.state === 'stopped') {
    return details(
      route(
        ROUTES.ACTIVITY,
        {},
        {
          aba: ACTIVITY_TABS.RUNS,
          ver: RUN_VIEWS.BACKGROUND,
          tipo: item.kind,
        }
      )
    );
  }
  if (item.kind === 'pending_analysis') {
    return {
      to: route('crm_attendance', {}, { tab: 'pending' }),
      label: t('INBOX.WORK.LINKS.PENDING'),
    };
  }
  if (item.kind === REVIEW_REPLIES) {
    return {
      to: route('google_business_reviews', {}, { status: 'suggested' }),
      label: t('INBOX.WORK.LINKS.REVIEWS'),
    };
  }
  if (item.kind === COMMENT_REPLIES) {
    return {
      to: route('instagram_comments', {}, { filter: 'needs_you' }),
      label: t('INBOX.WORK.LINKS.COMMENTS'),
    };
  }
  const rates =
    ['daily_audit', 'audit_on_demand'].includes(item.kind) ||
    item.only === 'evaluate';
  if (rates) {
    return {
      to: route(ROUTES.ACTIVITY, {}, { aba: ACTIVITY_TABS.CONVERSATIONS }),
      label: t('INBOX.WORK.LINKS.AUDIT'),
    };
  }
  return {
    to: route(ROUTES.KNOWLEDGE, {}, { aba: 'aprovar' }),
    label: t('INBOX.WORK.LINKS.SUGGESTIONS'),
  };
};
