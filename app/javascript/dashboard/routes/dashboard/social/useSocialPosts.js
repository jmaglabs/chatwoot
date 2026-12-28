import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import SocialPostsAPI from 'dashboard/api/socialPosts';
import { failureOf } from '../instagramComments/errors';
import { dayIn } from './calendar';

// To reach an older month, at most this many pages of each network at a time.
const PAGES_AT_ONCE = 5;

const newestFirst = (a, b) => b.posted_at - a.posted_at || b.id - a.id;

// The posts of all inboxes together: what Chatwoot keeps shows at once, then
// the newest ones come from each network.
export function useSocialPosts() {
  const { t } = useI18n();
  const reading = useAbortableRequest();
  const syncing = useAbortableRequest();

  const postsById = ref(new Map());
  const inboxes = ref([]);
  const timezone = ref('UTC');
  const nextPage = ref(null);
  // By inbox: { after, oldest, failure }. No `after`: everything was read;
  // `oldest` is Infinity while only empty pages came.
  const synced = ref({});
  const isFirstLoad = ref(true);
  const loadError = ref('');
  const filters = ref({});

  const posts = computed(() => [...postsById.value.values()].sort(newestFirst));
  const shownInboxes = computed(() =>
    inboxes.value.filter(
      ({ id }) => !filters.value.inboxId || id === filters.value.inboxId
    )
  );
  const failures = computed(() =>
    shownInboxes.value
      .map(({ id }) => ({ inboxId: id, failure: synced.value[id]?.failure }))
      .filter(({ failure }) => failure)
  );

  const keep = list => {
    const merged = new Map(postsById.value);
    list
      .filter(post => post.posted_at)
      .forEach(post => merged.set(post.id, post));
    postsById.value = merged;
  };

  const read = async params => {
    const response = await reading.run(signal =>
      SocialPostsAPI.get({ inbox_id: filters.value.inboxId, ...params, signal })
    );
    if (!response) return null;
    const { payload, meta } = response.data;
    inboxes.value = meta.inboxes;
    timezone.value = meta.timezone;
    keep(payload);
    return meta;
  };

  const syncInbox = async (inboxId, signal) => {
    const before = synced.value[inboxId];
    try {
      const { data } = await SocialPostsAPI.sync({
        inbox_id: inboxId,
        after: before?.after,
        signal,
      });
      keep(data.payload);
      const times = data.payload.map(post => post.posted_at).filter(Boolean);
      synced.value = {
        ...synced.value,
        [inboxId]: {
          after: data.meta.after,
          oldest: Math.min(before?.oldest ?? Infinity, ...times),
        },
      };
      return true;
    } catch (error) {
      if (signal.aborted) throw error;
      synced.value = {
        ...synced.value,
        [inboxId]: {
          ...before,
          failure: failureOf(error, t('INSTAGRAM_COMMENTS.SYNC_ERROR_UNKNOWN')),
        },
      };
      return false;
    }
  };

  const canSync = id => !synced.value[id] || Boolean(synced.value[id].after);
  const pendingInboxes = () =>
    shownInboxes.value.map(({ id }) => id).filter(canSync);

  const sync = () =>
    syncing.run(signal =>
      Promise.all(pendingInboxes().map(id => syncInbox(id, signal)))
    );

  // The older pages that the month still needs.
  const syncMonth = month => {
    const isMissing = id => {
      if (!canSync(id)) return false;
      const { oldest } = synced.value[id] || {};
      return (
        !Number.isFinite(oldest) ||
        dayIn(oldest, timezone.value).slice(0, 7) >= month
      );
    };
    const reach = async (id, signal, pages = PAGES_AT_ONCE) => {
      if (!pages || !isMissing(id)) return;
      if (await syncInbox(id, signal)) await reach(id, signal, pages - 1);
    };
    return syncing.run(signal =>
      Promise.all(shownInboxes.value.map(({ id }) => reach(id, signal)))
    );
  };

  // month: '2026-12' for the calendar; without it, the list.
  const load = async ({ inboxId, month } = {}) => {
    syncing.abort();
    // The list has no gaps: what the calendar brought of other months leaves.
    const isOther = inboxId !== filters.value.inboxId;
    if (isOther || !month) postsById.value = new Map();
    filters.value = { inboxId, month };
    isFirstLoad.value = !postsById.value.size;
    loadError.value = '';
    try {
      const meta = await read({ month });
      if (!meta) return;
      nextPage.value = meta.next_page;
      isFirstLoad.value = false;
      if (month) await syncMonth(month);
      else if (shownInboxes.value.some(({ id }) => !synced.value[id]))
        await sync();
    } catch {
      isFirstLoad.value = false;
      loadError.value = t('SOCIAL_MEDIA.POSTS.LOAD_ERROR');
    }
  };

  const loadMore = async () => {
    if (filters.value.month) {
      await syncMonth(filters.value.month);
    } else if (nextPage.value) {
      try {
        const meta = await read({ page: nextPage.value });
        if (meta) nextPage.value = meta.next_page;
      } catch {
        useAlert(t('SOCIAL_MEDIA.POSTS.LOAD_ERROR'));
      }
    } else {
      await sync();
    }
  };

  // After a failure: the page that did not come.
  const retry = inboxId => syncing.run(signal => syncInbox(inboxId, signal));

  return {
    posts,
    inboxes,
    timezone,
    failures,
    isFirstLoad,
    loadError,
    isSyncing: syncing.isPending,
    isLoadingMore: computed(
      () => reading.isPending.value || syncing.isPending.value
    ),
    hasMore: computed(() =>
      Boolean(
        nextPage.value ||
          shownInboxes.value.some(({ id }) => synced.value[id]?.after)
      )
    ),
    load,
    loadMore,
    retry,
  };
}
