import { computed, onScopeDispose, ref } from 'vue';
import camelcaseKeys from 'camelcase-keys';
import BulkOperationsAPI from 'dashboard/api/bulkOperations';

const FIRST_CHECK = 500;
const LONGEST_WAIT = 3000;

/**
 * A bulk action that runs on the server, in two steps: `prepare` freezes the items and
 * says how many they are, `run` starts the action and follows it to the end.
 */
export function useBulkOperation() {
  const selection = ref(null);
  const operation = ref(null);
  let timer = null;
  let attempt = 0;

  const progress = computed(() => {
    const { total = 0, processed = 0 } = operation.value || {};
    return total ? Math.round((processed / total) * 100) : 0;
  });

  // Also drops the answer of a request that is still on its way.
  const stop = () => {
    clearTimeout(timer);
    attempt += 1;
  };
  onScopeDispose(stop);

  const reset = () => {
    stop();
    selection.value = null;
    operation.value = null;
  };

  // Resolves with null when another preparation replaced this one.
  const prepare = async ({ type, ids, filters }) => {
    reset();
    const current = attempt;
    const { data } = await BulkOperationsAPI.select({ type, ids, filters });
    if (current !== attempt) return null;

    selection.value = camelcaseKeys(data);
    return selection.value;
  };

  const follow = (id, onFinish, wait = FIRST_CHECK) => {
    const current = attempt;
    timer = setTimeout(async () => {
      let latest = operation.value;
      try {
        const { data } = await BulkOperationsAPI.show(id);
        latest = camelcaseKeys(data, { deep: true });
      } catch {
        // The action goes on without this screen, so one lost answer is not the end.
      }
      if (current !== attempt) return;
      operation.value = latest;
      if (operation.value?.finished) onFinish(operation.value);
      else follow(id, onFinish, Math.min(wait * 1.5, LONGEST_WAIT));
    }, wait);
  };

  // Resolves as soon as the server accepts the action; `onFinish` gets the result.
  const run = async ({ action, labels, confirmCount, onFinish }) => {
    const { data } = await BulkOperationsAPI.create({
      selection_id: selection.value.id,
      action_name: action,
      confirm_count: confirmCount,
      ...(labels ? { labels } : {}),
    });
    if (!data?.id) return null;

    operation.value = camelcaseKeys(data, { deep: true });
    if (operation.value.finished) onFinish(operation.value);
    else follow(data.id, onFinish);
    return operation.value;
  };

  return { selection, operation, progress, prepare, run, reset };
}
