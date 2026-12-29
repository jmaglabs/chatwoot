// Cards of the panel at the top of the Caixa de Entrada. Each card shows a
// number of GET notifications/summary and opens the list with the same
// filter the server used to count it (NotificationFinder). The cards are the
// only filter row of the page: no card marked means "Tudo".
// Cards with `page` count something that lives on another page (conversations,
// alerts, calls, AI runs) and open that page with the same filter instead.
// Não lidas, Conversas, Aguardando resposta and Atribuídas a mim count the
// conversations themselves (imported ones and the ones of the team included),
// not the notifications of the person: they open the Conversas page and show
// even before the numbers arrive (alwaysShown).

import { CALL_LOG_ROUTE } from 'dashboard/routes/dashboard/callLog/callLog.routes';
import { ATTENDANCE_ROUTE } from 'dashboard/routes/dashboard/crm/attendance/attendance.routes';
import { ROUTES as AI_ROUTES } from 'dashboard/routes/dashboard/crm/aiAgents/helpers';
import { WEBMAIL_ROUTES } from 'dashboard/routes/dashboard/webmail/helpers/folders';
import { DEFAULT_INBOX_TAB } from './inboxFilters';

// The default view: every notification, no card marked.
export const ALL_VIEW = Object.freeze({ tab: DEFAULT_INBOX_TAB, reasons: [] });

// unreadOnly: the number counts only what is unread (conversations or
// notifications), so the card has to say "não lidas".
export const SUMMARY_TILES = [
  {
    key: 'unread',
    unreadOnly: true,
    icon: 'i-lucide-circle-dot',
    color: 'text-n-blue-11',
    alwaysShown: true,
    page: { name: 'home', query: { summary: 'unread' } },
    count: summary => summary?.unread?.total,
  },
  {
    key: 'conversations',
    unreadOnly: true,
    icon: 'i-lucide-messages-square',
    color: 'text-n-teal-11',
    alwaysShown: true,
    page: { name: 'home', query: { summary: 'unread' } },
    count: summary => summary?.unread?.conversations,
  },
  {
    key: 'emails',
    unreadOnly: true,
    icon: 'i-lucide-mail',
    color: 'text-n-iris-11',
    view: { tab: 'emails', reasons: [] },
    count: summary => summary?.unread?.emails,
  },
  {
    key: 'mentions',
    unreadOnly: true,
    icon: 'i-lucide-at-sign',
    color: 'text-n-blue-11',
    view: { tab: 'mentions', reasons: [] },
    count: summary => summary?.unread?.mentions,
  },
  {
    key: 'waiting',
    icon: 'i-lucide-hourglass',
    color: 'text-n-amber-11',
    alwaysShown: true,
    page: { name: 'conversation_waiting' },
    count: summary => summary?.waiting?.count,
  },
  {
    key: 'assigned',
    icon: 'i-lucide-user-check',
    color: 'text-n-slate-11',
    alwaysShown: true,
    page: { name: 'home', query: { summary: 'mine' } },
    count: summary => summary?.assigned_to_me,
  },
  {
    key: 'followups',
    icon: 'i-lucide-calendar-clock',
    color: 'text-n-amber-11',
    view: { tab: 'all', reasons: ['followup_today'] },
    count: summary => summary?.followups_today,
  },
  {
    key: 'whatsapp_window',
    icon: 'i-lucide-timer',
    color: 'text-n-amber-11',
    page: { name: 'conversation_whatsapp_window' },
    count: summary => summary?.whatsapp_window,
  },
  {
    key: 'ai_alerts',
    icon: 'i-lucide-bot',
    color: 'text-n-ruby-11',
    page: { name: ATTENDANCE_ROUTE, query: { tab: 'guidance' } },
    count: summary => summary?.ai_alerts,
  },
  {
    key: 'missed_calls',
    icon: 'i-lucide-phone-missed',
    color: 'text-n-amber-11',
    page: {
      name: CALL_LOG_ROUTE,
      query: { situation: 'unreturned', period: 'week' },
    },
    count: summary => summary?.missed_calls,
  },
  {
    key: 'ai_failures',
    icon: 'i-lucide-triangle-alert',
    color: 'text-n-ruby-11',
    page: { name: AI_ROUTES.RUNS, query: { failures: '1' } },
    count: summary => summary?.ai_failures,
  },
];

// With email accounts in the Webmail, the E-mails card shows the same number
// as the sidebar (unread emails) and opens the Webmail. Without them it stays
// a filter of the notifications about emails.
const webmailTile = (tile, unread) => ({
  ...tile,
  view: undefined,
  hint: 'emails_webmail',
  page: { name: WEBMAIL_ROUTES.DASHBOARD },
  count: () => unread,
});

// The cards to draw. The server sends no number (null) for a page the person
// cannot open or a feature that is off: that card stays out.
export const summaryTiles = ({ summary = null, webmailUnread = null } = {}) =>
  SUMMARY_TILES.filter(
    tile =>
      !tile.page || tile.alwaysShown || typeof tile.count(summary) === 'number'
  ).map(tile =>
    tile.key === 'emails' && webmailUnread !== null
      ? webmailTile(tile, webmailUnread)
      : tile
  );

const sameItems = (list, other) =>
  list.length === other.length && list.every(item => other.includes(item));

// The card stays marked while the list shows exactly its filter.
export const isTileActive = (
  tile,
  { tab, reasons = [], inboxId = null } = {}
) =>
  !!tile.view &&
  !inboxId &&
  tile.view.tab === tab &&
  sameItems(tile.view.reasons, reasons);

// Nothing narrows the list: no card, reason or inbox filter.
export const isAllView = ({ tab, reasons = [], inboxId = null } = {}) =>
  !inboxId && tab === ALL_VIEW.tab && reasons.length === 0;

export const activeTileOf = (view, tiles = SUMMARY_TILES) =>
  tiles.find(tile => isTileActive(tile, view)) || null;

// A click on the marked card takes it off and goes back to "Tudo".
export const tileClickView = (tile, view) =>
  isTileActive(tile, view) ? { ...ALL_VIEW, reasons: [] } : tile.view;

// The marked card is the filter row while the Resumo is open and the card is
// on screen. Hidden Resumo, no marked card or a card scrolled out of the list:
// the filter shows as chips (name + X), so it never disappears.
export const shouldShowFilterChips = ({
  collapsed = false,
  activeTile = null,
  activeTileVisible = true,
} = {}) => collapsed || !activeTile || !activeTileVisible;
