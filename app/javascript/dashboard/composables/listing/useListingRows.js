import { computed, ref, unref } from 'vue';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';

/**
 * Loads one page of a list and says what the page must show: first load, reload with the
 * rows still on the screen, error or rows.
 *
 * @param {Object} options
 * @param {(signal: AbortSignal) => Promise} options.fetch - Resolves with null when aborted.
 * @param {(error) => string} options.errorMessage
 * @param {import('vue').Ref<Array>} options.rows
 * @param {import('vue').Ref<string>} options.context - Changes when the list becomes another
 *   one, whose rows must not be mixed with the ones on the screen.
 */
export function useListingRows({ fetch, errorMessage, rows, context }) {
  const { run, isPending } = useAbortableRequest();
  const loadedContext = ref(null);
  const error = ref('');

  const load = async () => {
    const current = unref(context);
    error.value = '';
    try {
      const result = await run(fetch, { onAbort: null });
      if (result === null) return null;
      loadedContext.value = current;
      return result;
    } catch (failure) {
      loadedContext.value = current;
      error.value = errorMessage(failure);
      return null;
    }
  };

  const isOtherList = computed(() => loadedContext.value !== unref(context));
  const isFirstLoad = computed(
    () => isOtherList.value || (isPending.value && !unref(rows).length)
  );
  const isReloading = computed(() => isPending.value && !isFirstLoad.value);

  return { load, error, isFirstLoad, isReloading };
}
