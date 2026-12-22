import { computed, reactive, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { debounce } from '@chatwoot/utils';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { situationFromQuery } from 'dashboard/components-next/listing/situation';

const SEARCH_DELAY = 300;

const parseSort = sort => ({
  sort: sort.replace(/^-/, ''),
  order: sort.startsWith('-') ? '-' : '',
});

/**
 * What a list page shows: page, search, situation and order. The first three live in the
 * address, so a reload, a shared link and the back button bring the same list.
 *
 * @param {Object} options
 * @param {string[]} options.routeNames - Routes of the page. In others the address belongs
 *   to somebody else and is ignored (while the page is being left).
 * @param {string[]} options.situations - Situations that the list can filter by.
 * @param {string} options.sortSetting - User setting that keeps the order.
 * @param {string} options.defaultSort - "-" in front means descending.
 * @param {Object<string, string[]>} [options.addressFilters] - More filters kept in the
 *   address, each with the values it accepts (others read as empty).
 */
export function useListingView({
  routeNames,
  situations,
  sortSetting,
  defaultSort,
  addressFilters = {},
}) {
  const route = useRoute();
  const router = useRouter();
  const { uiSettings, updateUISettings } = useUISettings();

  const isOnPage = computed(() => routeNames.includes(route.name));
  const fromAddress = () => ({
    page: Math.max(Number.parseInt(route.query.page, 10) || 1, 1),
    search: route.query.search || '',
    situation: situationFromQuery(route.query.situation, situations),
    ...Object.fromEntries(
      Object.entries(addressFilters).map(([key, values]) => [
        key,
        situationFromQuery(route.query[key], values),
      ])
    ),
  });

  const view = reactive(fromAddress());
  // What is in the search box, ahead of `view.search` while the person types.
  const searchText = ref(view.search);

  const sortState = reactive(
    parseSort(uiSettings.value?.[sortSetting] || defaultSort)
  );
  const sortAttr = computed(() => `${sortState.order}${sortState.sort}`);

  // Anything but a page change goes back to the first page.
  const change = patch => {
    Object.assign(view, { page: 1, ...patch });
    const query = { ...route.query };
    Object.entries({ ...view }).forEach(([key, value]) => {
      if (value && !(key === 'page' && value === 1)) query[key] = String(value);
      else delete query[key];
    });
    router.replace({ query });
  };

  const applySearch = debounce(() => {
    if (isOnPage.value) change({ search: searchText.value.trim() });
  }, SEARCH_DELAY);
  const search = value => {
    searchText.value = value;
    applySearch();
  };

  const setSort = ({ sort, order }) => {
    Object.assign(sortState, { sort, order });
    change({});
    updateUISettings({ [sortSetting]: sortAttr.value });
  };

  watch(
    () => route.query,
    () => {
      if (!isOnPage.value) return;
      const next = fromAddress();
      if (next.search !== view.search) searchText.value = next.search;
      Object.assign(view, next);
    }
  );

  // The settings arrive after the page on a reload.
  watch(
    () => uiSettings.value?.[sortSetting],
    sort => sort && Object.assign(sortState, parseSort(sort))
  );

  return {
    view,
    searchText,
    sortState,
    sortAttr,
    isOnPage,
    change,
    search,
    setSort,
  };
}
