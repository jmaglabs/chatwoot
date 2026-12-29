import { computed, onBeforeUnmount, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import GoogleBusinessReviewsAPI from 'dashboard/api/googleBusinessReviews';

// The next one would fail for the same reason, or Google is not saying whether
// it took the answer.
const STOP_CODES = [
  'token_required',
  'profiles_unchecked',
  'token_refused',
  'permission_missing',
  'oauth_app_refused',
  'project_not_approved',
  'api_disabled',
  'access_denied',
  'limit',
  'unreachable',
  'too_slow',
  'reply_unconfirmed',
];

const ACTIONS = {
  approve: ({ id, text, version }) =>
    GoogleBusinessReviewsAPI.approveSuggestion(id, { text, version }),
  refuse: ({ id }) => GoogleBusinessReviewsAPI.refuseSuggestion(id),
};

// Approves or refuses several suggestions of the screen, one request at a time.
// writing: the ids somebody is editing; those stay out.
export function useSuggestionQueue({ reviews, writing, replace, drop }) {
  const { t } = useI18n();

  const picked = ref([]);
  const progress = ref(null);
  const result = ref(null);
  let isStopped = false;

  const choices = computed(() =>
    reviews.value.filter(
      ({ id, suggestion }) =>
        suggestion?.status === 'waiting' && !writing.value.includes(id)
    )
  );
  const chosen = computed(() =>
    choices.value.filter(({ id }) => picked.value.includes(id))
  );
  const isAllChosen = computed(
    () =>
      choices.value.length > 0 && chosen.value.length === choices.value.length
  );

  const choose = (id, isChosen) => {
    picked.value = isChosen
      ? [...picked.value, id]
      : picked.value.filter(item => item !== id);
  };
  const chooseAll = isChosen => {
    picked.value = isChosen ? choices.value.map(({ id }) => id) : [];
  };

  // What is on the screen now: it is what goes out, even if the list changes.
  const snapshot = () =>
    chosen.value.map(({ id, version, suggestion }) => ({
      id,
      version,
      text: suggestion.text,
    }));

  const failed = (failure, id) => {
    const { message, code, review } = failure?.response?.data || {};
    if (review) replace(review);
    if (review === null) drop(id);
    return {
      message: message || t('GOOGLE_BUSINESS.REVIEWS.REPLY.UNKNOWN_ERROR'),
      // Without an answer of the server nobody knows what happened.
      isLast: !code || STOP_CODES.includes(code),
    };
  };

  const run = async (kind, items) => {
    if (progress.value || !items.length) return;
    isStopped = false;
    result.value = null;
    progress.value = { kind, done: 0, total: items.length };
    const failures = new Map();
    let succeeded = 0;

    // One at a time, on purpose: the next only goes after the answer of this one.
    const next = async index => {
      if (index === items.length || isStopped) return;
      const item = items[index];
      let isLast = false;
      try {
        const { data } = await ACTIONS[kind](item);
        succeeded += 1;
        replace(data);
      } catch (failure) {
        const problem = failed(failure, item.id);
        isLast = problem.isLast;
        failures.set(problem.message, (failures.get(problem.message) || 0) + 1);
      }
      choose(item.id, false);
      progress.value = { ...progress.value, done: index + 1 };
      if (!isLast) await next(index + 1);
    };
    await next(0);

    result.value = {
      kind,
      succeeded,
      total: items.length,
      left: items.length - progress.value.done,
      failures: [...failures].map(([message, count]) => ({ message, count })),
    };
    progress.value = null;
  };

  // What was already sent stays sent.
  const stop = () => {
    isStopped = true;
  };
  const dismiss = () => {
    result.value = null;
  };
  const reset = () => {
    stop();
    picked.value = [];
    dismiss();
  };
  onBeforeUnmount(stop);

  return {
    choices,
    chosen,
    isAllChosen,
    progress,
    result,
    choose,
    chooseAll,
    snapshot,
    run,
    stop,
    dismiss,
    reset,
  };
}
