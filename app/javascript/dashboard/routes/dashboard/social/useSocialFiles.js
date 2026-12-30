import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useDebounceFn } from '@vueuse/core';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import SocialCollectionsAPI from 'dashboard/api/socialCollections';
import SocialFilesAPI from 'dashboard/api/socialFiles';

const SEARCH_DELAY = 300;

// The files of the library, one page at a time. The first load is of who uses
// it; a change of the search or of a filter loads again.
export function useSocialFiles({ kind: firstKind = '' } = {}) {
  const { t } = useI18n();
  const { run, isPending } = useAbortableRequest();

  const files = ref([]);
  const meta = ref(null); // { total, per_page, limits }
  const collections = ref([]);
  const loadError = ref('');

  const search = ref('');
  const searched = ref(''); // what the list shows, a moment after the typing
  const kind = ref(firstKind);
  const collectionId = ref('');
  const page = ref(1);

  const load = async () => {
    loadError.value = '';
    try {
      const responses = await run(signal =>
        Promise.all([
          SocialFilesAPI.get({
            q: searched.value || undefined,
            kind: kind.value || undefined,
            collection_id: collectionId.value || undefined,
            page: page.value,
            signal,
          }),
          SocialCollectionsAPI.get(),
        ])
      );
      if (!responses) return;
      const [{ data }, { data: collectionData }] = responses;
      files.value = data.payload;
      meta.value = data.meta;
      collections.value = collectionData.payload;
      // The last file of the last page may be gone.
      if (!files.value.length && page.value > 1) page.value = 1;
    } catch {
      loadError.value = t('SOCIAL_MEDIA.LIBRARY.LOAD_ERROR');
    }
  };

  watch(
    search,
    useDebounceFn(text => {
      searched.value = text.trim();
    }, SEARCH_DELAY)
  );
  watch([searched, kind, collectionId], () => {
    page.value = 1;
  });
  watch([searched, kind, collectionId, page], load);

  return {
    files,
    meta,
    collections,
    loadError,
    isPending,
    isFiltered: computed(() => Boolean(searched.value || kind.value)),
    search,
    kind,
    collectionId,
    page,
    load,
  };
}
