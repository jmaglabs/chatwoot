import { computed, onScopeDispose, ref } from 'vue';
import camelcaseKeys from 'camelcase-keys';
import BulkOperationsAPI from 'dashboard/api/bulkOperations';

const FIRST_CHECK = 500;
const LONGEST_WAIT = 3000;
// About a minute without an answer.
const MOST_LOST_ANSWERS = 20;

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

  // The action goes on without this screen, so one lost answer is not the end. It gives
  // up when the server no longer knows the action, or after too many lost answers.
  const follow = (id, handlers, wait = FIRST_CHECK, lost = 0) => {
    const current = attempt;
    timer = setTimeout(async () => {
      let latest = null;
      let isGone = false;
      try {
        const { data } = await BulkOperationsAPI.show(id);
        latest = camelcaseKeys(data, { deep: true });
      } catch (error) {
        isGone = error?.response?.status === 404;
      }
      if (current !== attempt) return;
      if (latest) operation.value = latest;
      const lostNow = latest ? 0 : lost + 1;
      if (latest?.finished) handlers.onFinish();
      else if (isGone || lostNow >= MOST_LOST_ANSWERS) handlers.onLost();
      else follow(id, handlers, Math.min(wait * 1.5, LONGEST_WAIT), lostNow);
    }, wait);
  };

  // Resolves as soon as the server accepts the action. Then calls `onFinish` with the
  // result in `operation`, or `onLost` when the result cannot be known anymore.
  const run = async ({
    action,
    labels,
    values,
    confirmCount,
    onFinish,
    onLost,
  }) => {
    const { data } = await BulkOperationsAPI.create({
      selection_id: selection.value.id,
      action_name: action,
      confirm_count: confirmCount,
      ...(labels ? { labels } : {}),
      ...values,
    });
    if (!data?.id) return null;

    operation.value = camelcaseKeys(data, { deep: true });
    if (operation.value.finished) onFinish();
    else follow(data.id, { onFinish, onLost });
    return operation.value;
  };

  return { selection, operation, progress, prepare, run, reset };
}
