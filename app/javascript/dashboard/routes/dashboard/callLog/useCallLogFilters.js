import { computed } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { endOfDay, getUnixTime, parseISO, startOfDay, subDays } from 'date-fns';

export const CUSTOM_PERIOD = 'custom';
// Days before today that each period includes.
const PERIOD_DAYS = { today: 0, week: 6, month: 29, quarter: 89 };
export const PERIODS = [...Object.keys(PERIOD_DAYS), CUSTOM_PERIOD];
export const DIRECTIONS = ['inbound', 'outbound'];
export const SOURCES = ['whatsapp', 'twilio', 'video'];

const KEYS = [
  'period',
  'from',
  'to',
  'channel',
  'direction',
  'agent',
  'recorded',
];
const INBOX_PREFIX = 'inbox-';
export const inboxChannel = id => `${INBOX_PREFIX}${id}`;

const dayOf = text => {
  const day = parseISO(text || '');
  return Number.isNaN(day.getTime()) ? null : day;
};

// Starts and ends of days of who is looking, in seconds.
const periodParams = ({ period, from, to }) => {
  if (period in PERIOD_DAYS) {
    const first = subDays(new Date(), PERIOD_DAYS[period]);
    return { since: getUnixTime(startOfDay(first)) };
  }
  if (period !== CUSTOM_PERIOD) return {};
  const first = dayOf(from);
  const last = dayOf(to);
  return {
    ...(first && { since: getUnixTime(startOfDay(first)) }),
    ...(last && { until: getUnixTime(endOfDay(last)) }),
  };
};

const channelParams = channel => {
  if (SOURCES.includes(channel)) return { source: channel };
  if (!channel.startsWith(INBOX_PREFIX)) return {};
  return { inbox_id: channel.slice(INBOX_PREFIX.length) };
};

/**
 * Filters of the "Ligações" page besides search and situation. They live in the address
 * too, so a reload, a shared link and the back button bring the same list.
 */
export function useCallLogFilters() {
  const route = useRoute();
  const router = useRouter();

  const filters = computed(() =>
    Object.fromEntries(KEYS.map(key => [key, String(route.query[key] || '')]))
  );

  const params = computed(() => {
    const { channel, direction, agent, recorded } = filters.value;
    return {
      ...periodParams(filters.value),
      ...channelParams(channel),
      ...(DIRECTIONS.includes(direction) && { direction }),
      ...(agent && { agent_id: agent }),
      ...(recorded && { recorded: true }),
    };
  });

  const activeCount = computed(
    () =>
      ['period', 'channel', 'direction', 'agent', 'recorded'].filter(
        key => filters.value[key]
      ).length
  );

  // Back to the first page: the current one may not exist in the new list.
  const setFilters = patch => {
    const query = { ...route.query };
    delete query.page;
    Object.entries(patch).forEach(([key, value]) => {
      if (value) query[key] = String(value);
      else delete query[key];
    });
    router.replace({ query });
  };

  const emptyFilters = Object.fromEntries(KEYS.map(key => [key, '']));

  return { filters, params, activeCount, setFilters, emptyFilters };
}
