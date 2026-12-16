import { ref } from 'vue';
import WebmailAPI from 'dashboard/api/webmail';

const DEFAULT_META = { total: 0, page: 1, perPage: 25 };

// Threads of the current folder/label page. Lives in the mailbox page so the
// read view can offer previous/next over the same list. Only the response of
// the latest request is applied, so fast folder switches never show stale
// rows.
export const useMailboxList = () => {
  const threads = ref([]);
  const meta = ref({ ...DEFAULT_META });
  const isLoading = ref(false);
  const hasError = ref(false);
  const hasLoaded = ref(false);
  let latestRequest = 0;

  // `silent` refreshes (realtime, after an action) keep the rows on screen
  // and ignore errors.
  const fetchThreads = async (params = {}, { silent = false } = {}) => {
    latestRequest += 1;
    const request = latestRequest;
    if (!silent) {
      isLoading.value = true;
      hasError.value = false;
    }

    try {
      const { data } = await WebmailAPI.getThreads(params);
      if (request !== latestRequest) return;
      threads.value = data?.payload || [];
      meta.value = {
        total: data?.meta?.total || 0,
        page: data?.meta?.page || 1,
        perPage: data?.meta?.per_page || DEFAULT_META.perPage,
      };
      hasError.value = false;
      hasLoaded.value = true;
    } catch (error) {
      if (request !== latestRequest || silent) return;
      threads.value = [];
      meta.value = { ...DEFAULT_META };
      hasError.value = true;
    } finally {
      if (request === latestRequest) isLoading.value = false;
    }
  };

  const updateThreads = (ids = [], changes = {}) => {
    const targets = new Set(ids.map(Number));
    threads.value = threads.value.map(thread =>
      targets.has(thread.id) ? { ...thread, ...changes } : thread
    );
  };

  return {
    threads,
    meta,
    isLoading,
    hasError,
    hasLoaded,
    fetchThreads,
    updateThreads,
  };
};
