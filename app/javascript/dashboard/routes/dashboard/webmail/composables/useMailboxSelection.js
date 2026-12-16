import { computed, ref, unref, watch } from 'vue';

// Checkbox selection for the mailbox list. Ids that leave the page (after a
// refresh, an action or a page change) are dropped from the selection.
export const useMailboxSelection = items => {
  const selectedIds = ref([]);

  const visibleIds = computed(() => (unref(items) || []).map(item => item.id));

  const isSelected = id => selectedIds.value.includes(id);

  const selectedCount = computed(() => selectedIds.value.length);

  const allSelected = computed(
    () =>
      visibleIds.value.length > 0 &&
      visibleIds.value.every(id => selectedIds.value.includes(id))
  );

  const someSelected = computed(
    () => selectedIds.value.length > 0 && !allSelected.value
  );

  const toggle = id => {
    selectedIds.value = isSelected(id)
      ? selectedIds.value.filter(selectedId => selectedId !== id)
      : [...selectedIds.value, id];
  };

  const toggleAll = () => {
    selectedIds.value = allSelected.value ? [] : [...visibleIds.value];
  };

  const clear = () => {
    selectedIds.value = [];
  };

  watch(visibleIds, ids => {
    selectedIds.value = selectedIds.value.filter(id => ids.includes(id));
  });

  return {
    selectedIds,
    selectedCount,
    allSelected,
    someSelected,
    isSelected,
    toggle,
    toggleAll,
    clear,
  };
};
