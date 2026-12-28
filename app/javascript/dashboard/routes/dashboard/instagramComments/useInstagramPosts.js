import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import InstagramPostsAPI from 'dashboard/api/instagramPosts';
import { failureOf } from './errors';

const newestFirst = (a, b) =>
  (b.posted_at || 0) - (a.posted_at || 0) || b.id - a.id;

// The posts of an inbox: what Chatwoot keeps shows at once, then the newest
// ones come from Instagram or Facebook.
export function useInstagramPosts() {
  const { t } = useI18n();
  const reading = useAbortableRequest();
  const syncing = useAbortableRequest();

  const postsById = ref(new Map());
  const inboxes = ref([]);
  const inboxId = ref(null);
  const awaitingCount = ref(0);
  const cursor = ref(null);
  const isFirstLoad = ref(true);
  const loadError = ref('');
  const syncError = ref(null);

  const posts = computed(() => [...postsById.value.values()].sort(newestFirst));

  const keep = list => {
    const merged = new Map(postsById.value);
    list.forEach(post => merged.set(post.id, post));
    postsById.value = merged;
  };

  const read = async requestedInboxId => {
    const response = await reading.run(signal =>
      InstagramPostsAPI.get({ inbox_id: requestedInboxId, signal })
    );
    if (!response) return false;
    const { payload, meta } = response.data;
    inboxes.value = meta.inboxes;
    inboxId.value = meta.inbox_id;
    awaitingCount.value = meta.awaiting_count;
    keep(payload);
    return true;
  };

  const sync = async after => {
    syncError.value = null;
    try {
      const response = await syncing.run(signal =>
        InstagramPostsAPI.sync({ inbox_id: inboxId.value, after, signal })
      );
      if (!response) return;
      keep(response.data.payload);
      cursor.value = response.data.meta.after;
    } catch (error) {
      syncError.value = failureOf(
        error,
        t('INSTAGRAM_COMMENTS.SYNC_ERROR_UNKNOWN')
      );
    }
  };

  const load = async requestedInboxId => {
    syncing.abort();
    isFirstLoad.value = true;
    loadError.value = '';
    postsById.value = new Map();
    cursor.value = null;
    try {
      if (!(await read(requestedInboxId))) return;
      isFirstLoad.value = false;
      if (inboxId.value) sync();
    } catch {
      isFirstLoad.value = false;
      loadError.value = t('INSTAGRAM_COMMENTS.LOAD_ERROR');
    }
  };

  // The counts after a comment came or was answered. A failure keeps the ones shown.
  const refresh = async () => {
    if (isFirstLoad.value) return;
    await read(inboxId.value).catch(() => {});
  };

  return {
    posts,
    inboxes,
    inboxId,
    awaitingCount,
    isFirstLoad,
    loadError,
    syncError,
    isSyncing: syncing.isPending,
    hasMore: computed(() => Boolean(cursor.value)),
    load,
    sync: () => sync(),
    loadMore: () => sync(cursor.value),
    refresh,
  };
}
