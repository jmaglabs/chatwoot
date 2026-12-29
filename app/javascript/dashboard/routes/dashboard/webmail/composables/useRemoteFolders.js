import { onBeforeUnmount, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import WebmailAPI from 'dashboard/api/webmail';
import { serverErrorMessage } from '../helpers/errors';

const COUNT_ATTEMPTS = 3;
const COUNT_RETRY_MS = 3000;

// Folders of the email provider for one account (a ref with its inbox id, or
// null). The names come first; the counts take several seconds and come in a
// second request, which may find another one already counting.
export const useRemoteFolders = inboxId => {
  const { t } = useI18n();
  const folders = ref([]);
  const isLoading = ref(false);
  const errorMessage = ref('');
  let latestRequest = 0;
  let retryTimer = null;

  const fetchCounts = async (request, attempt = 1) => {
    try {
      const { data } = await WebmailAPI.getRemoteFolders({
        inboxId: inboxId.value,
        counts: true,
      });
      if (request !== latestRequest) return;
      folders.value = data.payload;
      if (data.meta.counts_pending && attempt < COUNT_ATTEMPTS) {
        retryTimer = setTimeout(
          () => fetchCounts(request, attempt + 1),
          COUNT_RETRY_MS
        );
      }
    } catch (error) {
      // The folders still open without their counts.
    }
  };

  const fetchRemoteFolders = async () => {
    latestRequest += 1;
    const request = latestRequest;
    clearTimeout(retryTimer);
    if (!inboxId.value) {
      isLoading.value = false;
      return;
    }
    isLoading.value = true;
    errorMessage.value = '';
    try {
      const { data } = await WebmailAPI.getRemoteFolders({
        inboxId: inboxId.value,
      });
      if (request !== latestRequest) return;
      folders.value = data.payload;
      if (data.meta.counts_pending) fetchCounts(request);
    } catch (error) {
      if (request !== latestRequest) return;
      folders.value = [];
      errorMessage.value = serverErrorMessage(
        error,
        t('WEBMAIL.REMOTE.LOAD_ERROR')
      );
    } finally {
      if (request === latestRequest) isLoading.value = false;
    }
  };

  watch(
    inboxId,
    () => {
      folders.value = [];
      errorMessage.value = '';
      fetchRemoteFolders();
    },
    { immediate: true }
  );

  onBeforeUnmount(() => {
    latestRequest += 1;
    clearTimeout(retryTimer);
  });

  return { folders, isLoading, errorMessage, fetchRemoteFolders };
};
