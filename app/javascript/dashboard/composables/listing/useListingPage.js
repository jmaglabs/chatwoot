import { computed, reactive, unref, watch } from 'vue';
import { useBulkSelection } from './useBulkSelection';
import { useListingRows } from './useListingRows';
import { useListingView } from './useListingView';

const ROWS_PER_PAGE = 25;

/**
 * Everything a list page (contacts, leads, companies) does with its rows: what is in the
 * address, loading, marks, and the filters that the server uses for "everything".
 *
 * @param {Object} options - Also takes the options of useListingView.
 * @param {import('vue').Ref<Object[]>} options.rows
 * @param {import('vue').Ref<number>} options.total
 * @param {import('vue').Ref<Object|null>} options.extraFilters - Filters besides search and
 *   situation, with the names that the server uses. Null while they are not known yet.
 * @param {(params: Object) => Promise} options.fetch - Gets signal, page, sort, per_page and
 *   the filters.
 * @param {(error) => string} options.errorMessage
 * @param {(situation: string) => Object} [options.situationFilters] - What each quick
 *   filter asks the server for.
 */
export function useListingPage({
  rows,
  total,
  extraFilters,
  fetch,
  errorMessage,
  situationFilters = situation => (situation ? { situation } : {}),
  ...viewOptions
}) {
  const listing = useListingView(viewOptions);
  const { view, sortAttr, isOnPage, change } = listing;

  const filters = computed(() => ({
    ...unref(extraFilters),
    ...(view.search && { q: view.search }),
    ...situationFilters(view.situation),
  }));
  const scope = computed(() => JSON.stringify(filters.value));
  const isReady = computed(
    () => isOnPage.value && unref(extraFilters) !== null
  );

  const { load, error, isReloading, ...loading } = useListingRows({
    rows,
    context: scope,
    errorMessage,
    fetch: signal =>
      fetch({
        ...filters.value,
        signal,
        page: view.page,
        sort: sortAttr.value,
        per_page: ROWS_PER_PAGE,
      }),
  });

  // The page no longer exists, for example after its last rows were deleted.
  const isPastTheEnd = computed(
    () => view.page > 1 && !unref(rows).length && unref(total) > 0
  );
  const isFirstLoad = computed(
    () => loading.isFirstLoad.value || isPastTheEnd.value
  );

  const reload = async () => {
    if (!isReady.value) return;
    const loaded = await load();
    if (loaded && isPastTheEnd.value) {
      change({ page: Math.ceil(unref(total) / ROWS_PER_PAGE) });
    }
  };

  watch(
    () =>
      isReady.value && JSON.stringify([scope.value, view.page, sortAttr.value]),
    reload,
    { immediate: true }
  );

  const selection = reactive(
    useBulkSelection({
      pageIds: computed(() => unref(rows).map(({ id }) => id)),
      total,
      scope,
    })
  );
  // What a bulk action is about to touch, for BulkOperationDialog.
  const selectionTarget = () =>
    selection.isEverything
      ? { filters: filters.value }
      : { ids: [...selection.markedIds] };

  const page = computed({
    get: () => view.page,
    set: value => change({ page: value }),
  });
  const situation = computed({
    get: () => view.situation,
    set: value => change({ situation: value }),
  });

  return {
    ...listing,
    page,
    situation,
    rowsPerPage: ROWS_PER_PAGE,
    selection,
    selectionTarget,
    error,
    isFirstLoad,
    isReloading,
    reload,
  };
}
