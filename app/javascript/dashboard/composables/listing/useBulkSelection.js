import { computed, ref, unref, watch } from 'vue';

/**
 * Marked rows of a list: some rows, kept from page to page, or everything in the filters.
 *
 * @param {Object} options
 * @param {import('vue').Ref<number[]>} options.pageIds - Rows on the page now.
 * @param {import('vue').Ref<number>} options.total - Rows in the filters, on every page.
 * @param {import('vue').Ref<string>} options.scope - Identifies the filters. The marks are
 *   dropped when it changes, so nobody acts on rows that left the screen with the filter.
 */
export function useBulkSelection({ pageIds, total, scope }) {
  const markedIds = ref(new Set());
  const isEverything = ref(false);

  const count = computed(() =>
    isEverything.value ? Number(unref(total)) || 0 : markedIds.value.size
  );
  const hasSelection = computed(() => count.value > 0);
  const isSelected = id => isEverything.value || markedIds.value.has(id);

  const markedOnPage = computed(() => unref(pageIds).filter(isSelected).length);
  const isPageSelected = computed(
    () =>
      unref(pageIds).length > 0 && markedOnPage.value === unref(pageIds).length
  );
  const isPagePartlySelected = computed(
    () => markedOnPage.value > 0 && !isPageSelected.value
  );
  const canSelectEverything = computed(
    () =>
      !isEverything.value &&
      isPageSelected.value &&
      Number(unref(total)) > count.value
  );

  const clear = () => {
    markedIds.value = new Set();
    isEverything.value = false;
  };

  // Unmarking one row out of "everything" goes back to the rows of this page.
  const toggle = (ids, checked) => {
    const next = new Set(isEverything.value ? unref(pageIds) : markedIds.value);
    isEverything.value = false;
    ids.forEach(id => (checked ? next.add(id) : next.delete(id)));
    markedIds.value = next;
  };
  const toggleRow = (id, checked) => toggle([id], checked);
  const togglePage = checked => {
    if (!checked && isEverything.value) clear();
    else toggle(unref(pageIds), checked);
  };
  const selectEverything = () => {
    isEverything.value = true;
  };

  watch(scope, clear);

  return {
    count,
    hasSelection,
    isEverything,
    markedIds,
    isSelected,
    isPageSelected,
    isPagePartlySelected,
    canSelectEverything,
    toggleRow,
    togglePage,
    selectEverything,
    clear,
  };
}
