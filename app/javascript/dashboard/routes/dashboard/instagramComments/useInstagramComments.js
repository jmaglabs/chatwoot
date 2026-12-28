import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import InstagramCommentsAPI from 'dashboard/api/instagramComments';
import InstagramPostsAPI from 'dashboard/api/instagramPosts';
import { failureOf } from './errors';

// The comment threads of one post, or of every post of the inbox (no postId).
// Every read brings again the pages already open, so the list never mixes old
// and new pages.
export function useInstagramComments({ inboxId, postId, filter }) {
  const { t } = useI18n();
  const reading = useAbortableRequest();
  const syncing = useAbortableRequest();

  const threads = ref([]);
  const openPages = ref(1);
  const nextPage = ref(null);
  const cursor = ref(null);
  const isLoading = ref(true);
  const loadError = ref('');
  const syncError = ref(null);

  const readPages = signal => {
    const found = new Map();
    const readPage = async page => {
      const { data } = await InstagramCommentsAPI.get({
        inbox_id: inboxId,
        post_id: postId || undefined,
        filter: filter.value || undefined,
        page,
        signal,
      });
      data.payload.forEach(thread => found.set(thread.id, thread));
      const next = data.meta.next_page;
      return next && next <= openPages.value ? readPage(next) : next;
    };
    return readPage(1).then(next => ({ threads: [...found.values()], next }));
  };

  const refresh = async () => {
    try {
      const result = await reading.run(readPages);
      if (!result) return;
      threads.value = result.threads;
      nextPage.value = result.next;
      loadError.value = '';
      isLoading.value = false;
    } catch {
      loadError.value = t('INSTAGRAM_COMMENTS.LOAD_ERROR');
      isLoading.value = false;
    }
  };

  const load = () => {
    threads.value = [];
    openPages.value = 1;
    nextPage.value = null;
    isLoading.value = true;
    return refresh();
  };

  const sync = async after => {
    if (!postId) return;
    syncError.value = null;
    try {
      const response = await syncing.run(signal =>
        InstagramPostsAPI.syncComments(postId, { after, signal })
      );
      if (!response) return;
      cursor.value = response.data.meta.after;
      await refresh();
    } catch (error) {
      syncError.value = failureOf(
        error,
        t('INSTAGRAM_COMMENTS.SYNC_ERROR_UNKNOWN')
      );
    }
  };

  // First what Chatwoot keeps; at its end, the older ones from the network.
  const loadMore = async () => {
    openPages.value += 1;
    if (nextPage.value) await refresh();
    else await sync(cursor.value);
  };

  const replaceThread = thread => {
    threads.value = threads.value.map(item =>
      item.id === thread.id ? thread : item
    );
  };

  watch(filter, load);
  load();
  sync();

  return {
    threads,
    isLoading,
    isReading: reading.isPending,
    isSyncing: syncing.isPending,
    hasMore: computed(() => Boolean(nextPage.value || cursor.value)),
    loadError,
    syncError,
    load,
    refresh,
    sync: () => sync(),
    loadMore,
    replaceThread,
  };
}
