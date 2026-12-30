import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useTimeoutFn } from '@vueuse/core';
import { useAlert } from 'dashboard/composables';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import SocialPublicationsAPI from 'dashboard/api/socialPublications';

const CHECK_EVERY = 5000;

export const isPublishing = ({ status }) => status === 'publishing';

// The posts made here that are not out yet. While one is on its way it is
// looked at from time to time; onSettled gets the ones that came to an end.
export function usePublications({ onSettled }) {
  const { t } = useI18n();
  const { run, isPending } = useAbortableRequest();

  const publications = ref([]);
  const counts = ref({});
  const inboxes = ref(null); // null until the first answer
  const googleProfiles = ref(null);
  const timezone = ref('UTC');
  const nextPage = ref(null);
  const isFirstLoad = ref(true);
  const loadError = ref('');
  let filters = {};

  const read = async params => {
    const response = await run(signal =>
      SocialPublicationsAPI.get({ ...filters, ...params, signal })
    );
    if (!response) return null;
    const { payload, meta } = response.data;
    counts.value = meta.counts;
    inboxes.value = meta.inboxes;
    googleProfiles.value = meta.google_profiles || [];
    timezone.value = meta.timezone;
    nextPage.value = meta.next_page;
    return payload;
  };

  // params: { status } or { month }, and inbox_id, google_profile_id or google.
  const load = async params => {
    filters = params;
    publications.value = [];
    isFirstLoad.value = true;
    loadError.value = '';
    try {
      const list = await read();
      if (!list) return;
      publications.value = list;
    } catch {
      loadError.value = t('SOCIAL_MEDIA.POSTS.LOAD_ERROR');
    }
    isFirstLoad.value = false;
  };

  const loadMore = async () => {
    try {
      const list = await read({ page: nextPage.value });
      if (list) publications.value = [...publications.value, ...list];
    } catch {
      useAlert(t('SOCIAL_MEDIA.POSTS.LOAD_ERROR'));
    }
  };

  const { start, stop } = useTimeoutFn(
    async () => {
      const before = publications.value;
      const answers = await Promise.all(
        before
          .filter(isPublishing)
          .map(({ id }) => SocialPublicationsAPI.show(id).catch(() => null))
      );
      if (before !== publications.value) return;
      const settled = answers
        .map(answer => answer?.data.payload)
        .filter(publication => publication && !isPublishing(publication));
      if (settled.length) onSettled(settled);
      else start();
    },
    CHECK_EVERY,
    { immediate: false }
  );
  watch(publications, list => (list.some(isPublishing) ? start() : stop()));

  return {
    publications,
    counts,
    inboxes,
    googleProfiles,
    timezone,
    isFirstLoad,
    loadError,
    isLoadingMore: isPending,
    hasMore: computed(() => Boolean(nextPage.value)),
    load,
    loadMore,
  };
}
