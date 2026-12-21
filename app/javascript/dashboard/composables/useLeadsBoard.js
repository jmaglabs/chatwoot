import { computed, reactive, ref, watch } from 'vue';
import { useCamelCase } from 'dashboard/composables/useTransformKeys';
import ContactAPI from 'dashboard/api/contacts';
import { LEAD_STATUSES } from 'dashboard/components-next/Contacts/Leads/lead';

const PER_PAGE = 20;
const emptyColumn = () => ({ items: [], total: 0, isLoadingMore: false });

/**
 * The leads as a board: one column for each situation, each with its own pages. The
 * last lead to change situation comes first.
 *
 * @param {Object} options
 * @param {import('vue').Ref<Object>} options.filters - Search, temperature and advanced
 *   filters (`payload`), with the names that the server uses.
 * @param {import('vue').Ref<boolean>} options.isReady
 * @param {(lead, changes) => Promise<Object|null>} options.changeLead
 */
export function useLeadsBoard({ filters, isReady, changeLead }) {
  const columns = reactive(
    Object.fromEntries(LEAD_STATUSES.map(status => [status, emptyColumn()]))
  );
  const isLoading = ref(true);
  const hasError = ref(false);
  const requests = {};

  const total = computed(() =>
    LEAD_STATUSES.reduce((sum, status) => sum + columns[status].total, 0)
  );

  // Resolves with null when a newer request for the same column replaced this one.
  const fetchPage = async (status, page) => {
    requests[status]?.abort();
    const request = new AbortController();
    requests[status] = request;
    const { payload, ...params } = filters.value;
    try {
      const { data } = await ContactAPI.list(
        {
          ...params,
          ...(payload && { queryPayload: { payload } }),
          leads: true,
          lead_status: status,
          sort: '-lead_status_changed_at',
          page,
          per_page: PER_PAGE,
        },
        { signal: request.signal }
      );
      return request.signal.aborted ? null : data;
    } catch (error) {
      if (request.signal.aborted) return null;
      throw error;
    }
  };

  const loadColumn = async status => {
    const data = await fetchPage(status, 1);
    if (!data) return;
    columns[status].items = useCamelCase(data.payload, { deep: true });
    columns[status].total = Number(data.meta.count);
  };

  const load = async (statuses = LEAD_STATUSES) => {
    hasError.value = false;
    try {
      await Promise.all(statuses.map(loadColumn));
    } catch (_) {
      hasError.value = true;
    } finally {
      isLoading.value = false;
    }
  };

  // Cards that moved shift the pages: the ones already on the screen are skipped.
  const loadMore = async status => {
    const column = columns[status];
    column.isLoadingMore = true;
    try {
      const page = Math.floor(column.items.length / PER_PAGE) + 1;
      const data = await fetchPage(status, page);
      if (!data) return;
      const shown = new Set(column.items.map(({ id }) => id));
      const next = useCamelCase(data.payload, { deep: true });
      column.items.push(...next.filter(({ id }) => !shown.has(id)));
      column.total = Number(data.meta.count);
    } catch (_) {
      hasError.value = true;
    } finally {
      column.isLoadingMore = false;
    }
  };

  const take = id =>
    LEAD_STATUSES.forEach(status => {
      const { items } = columns[status];
      const index = items.findIndex(item => item.id === id);
      if (index >= 0) items.splice(index, 1);
    });

  // Shows the card in the new column at once and puts it back when it was not saved.
  const moveLead = async (lead, status) => {
    const from = lead.leadMark.status;
    if (from === status) return;
    take(lead.id);
    columns[status].items.unshift(lead);
    columns[from].total -= 1;
    columns[status].total += 1;

    const saved = await changeLead(lead, { status });
    if (saved) {
      take(lead.id);
      columns[status].items.unshift({
        ...lead,
        leadMark: { ...lead.leadMark, ...useCamelCase(saved) },
      });
    } else {
      load([from, status]);
    }
  };

  const setTemperature = async (lead, temperature) => {
    const saved = await changeLead(lead, { temperature });
    if (saved) load([lead.leadMark.status]);
  };

  watch(
    () => isReady.value && JSON.stringify(filters.value),
    () => isReady.value && load(),
    { immediate: true }
  );

  return {
    columns,
    total,
    isLoading,
    hasError,
    load,
    loadMore,
    moveLead,
    setTemperature,
  };
}
