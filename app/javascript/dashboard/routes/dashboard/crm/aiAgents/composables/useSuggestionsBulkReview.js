import { computed, ref } from 'vue';
import CrmKnowledgeSuggestionsAPI from 'dashboard/api/crmKnowledgeSuggestions';

// How many go in one request (the API takes up to 50): small blocks keep each
// request short and show the progress.
export const BULK_BLOCK = 25;

// Several suggestions of the queue approved or rejected at once, as they are.
// onReviewed gets the answer of each block, so what was done is kept even when
// a later block fails. The one open for editing (editingId) stays out: approving
// it as it is would drop what the person typed.
export function useSuggestionsBulkReview({
  suggestions,
  editingId,
  onReviewed,
}) {
  const chosen = ref(new Set());
  // Why a suggestion could not be reviewed, by id.
  const failures = ref({});
  // { done, total } while a review runs.
  const progress = ref(null);

  // Only what is still in the list, in its order.
  const selectable = computed(() =>
    suggestions.value.map(row => row.id).filter(id => id !== editingId.value)
  );
  const selected = computed(() =>
    selectable.value.filter(id => chosen.value.has(id))
  );
  const allSelected = computed(
    () =>
      selectable.value.length > 0 &&
      selected.value.length === selectable.value.length
  );
  const isSelected = id => chosen.value.has(id);

  const toggle = (id, value) => {
    const next = new Set(chosen.value);
    if (value) next.add(id);
    else next.delete(id);
    chosen.value = next;
  };
  const toggleAll = value => {
    chosen.value = new Set(value ? selectable.value : []);
  };

  // => { reviewed, failed, gone, error } (counts; error: the request that broke).
  const run = async action => {
    if (progress.value || !selected.value.length) return null;
    const ids = selected.value;
    const result = { reviewed: 0, failed: 0, gone: 0, error: null };
    failures.value = {};
    progress.value = { done: 0, total: ids.length };
    try {
      for (let start = 0; start < ids.length; start += BULK_BLOCK) {
        const block = ids.slice(start, start + BULK_BLOCK);
        // One block after the other: the approvals of a contact or an agent
        // count against the same limits.
        // eslint-disable-next-line no-await-in-loop
        const { data } = await CrmKnowledgeSuggestionsAPI.bulkReview(
          action,
          block
        );
        const kept = (data.failed || []).filter(row => !row.gone);
        result.reviewed += (data.payload || []).length;
        result.failed += kept.length;
        result.gone += (data.failed || []).length - kept.length;
        failures.value = {
          ...failures.value,
          ...Object.fromEntries(kept.map(row => [row.id, row.message])),
        };
        onReviewed(data);
        progress.value = { done: start + block.length, total: ids.length };
      }
    } catch (error) {
      result.error = error;
    } finally {
      progress.value = null;
    }
    // What failed stays selected, to try again or reject.
    chosen.value = new Set(selected.value);
    return result;
  };

  return {
    selectable,
    selected,
    allSelected,
    isSelected,
    toggle,
    toggleAll,
    failures,
    progress,
    run,
  };
}
