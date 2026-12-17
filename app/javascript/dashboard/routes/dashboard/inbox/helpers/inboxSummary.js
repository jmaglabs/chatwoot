// Cards of the panel at the top of the Caixa de Entrada. Each card shows a
// number of GET notifications/summary and opens the list with the same
// filter the server used to count it (NotificationFinder).

export const SUMMARY_TILES = [
  {
    key: 'unread',
    icon: 'i-lucide-circle-dot',
    color: 'text-n-blue-11',
    view: { tab: 'unread', reasons: [] },
    count: summary => summary?.unread?.total,
  },
  {
    key: 'conversations',
    icon: 'i-lucide-messages-square',
    color: 'text-n-teal-11',
    view: { tab: 'conversations', reasons: [] },
    count: summary => summary?.unread?.conversations,
  },
  {
    key: 'emails',
    icon: 'i-lucide-mail',
    color: 'text-n-iris-11',
    view: { tab: 'emails', reasons: [] },
    count: summary => summary?.unread?.emails,
  },
  {
    key: 'mentions',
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
