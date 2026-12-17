// Cards of the panel at the top of the Caixa de Entrada. Each card shows a
// number of GET notifications/summary and opens the list with the same
// filter the server used to count it (NotificationFinder). The cards are the
// only filter row of the page: no card marked means "Tudo".

import { DEFAULT_INBOX_TAB } from './inboxFilters';

// The default view: every notification, no card marked.
export const ALL_VIEW = Object.freeze({ tab: DEFAULT_INBOX_TAB, reasons: [] });

// unreadOnly: the number counts only unread notifications (the click still
// opens the whole list), so the card has to say "não lidas".
export const SUMMARY_TILES = [
  {
    key: 'unread',
    unreadOnly: true,
    icon: 'i-lucide-circle-dot',
    color: 'text-n-blue-11',
    view: { tab: 'unread', reasons: [] },
    count: summary => summary?.unread?.total,
  },
  {
    key: 'conversations',
    unreadOnly: true,
    icon: 'i-lucide-messages-square',
    color: 'text-n-teal-11',
    view: { tab: 'conversations', reasons: [] },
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
    view: { tab: 'all', reasons: ['waiting'] },
    count: summary => summary?.waiting?.count,
  },
  {
    key: 'assigned',
    icon: 'i-lucide-user-check',
    color: 'text-n-slate-11',
    view: { tab: 'assigned', reasons: [] },
    count: summary => summary?.assigned_to_me,
  },
  {
    key: 'ai_alerts',
    icon: 'i-lucide-bot',
    color: 'text-n-ruby-11',
    view: { tab: 'all', reasons: ['ai_handoff'] },
    count: summary => summary?.ai_alerts,
  },
  {
    key: 'followups',
    icon: 'i-lucide-calendar-clock',
    color: 'text-n-amber-11',
    view: { tab: 'all', reasons: ['followup_today'] },
    count: summary => summary?.followups_today,
  },
];

const sameItems = (list, other) =>
  list.length === other.length && list.every(item => other.includes(item));

// The card stays marked while the list shows exactly its filter.
export const isTileActive = (
  tile,
  { tab, reasons = [], inboxId = null } = {}
) => !inboxId && tile.view.tab === tab && sameItems(tile.view.reasons, reasons);

// Nothing narrows the list: no card, reason or inbox filter.
export const isAllView = ({ tab, reasons = [], inboxId = null } = {}) =>
  !inboxId && tab === ALL_VIEW.tab && reasons.length === 0;

export const activeTileOf = view =>
  SUMMARY_TILES.find(tile => isTileActive(tile, view)) || null;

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
