import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import GoogleBusinessAPI from 'dashboard/api/googleBusiness';
import { errorText } from '../instagramComments/errors';

// What one profile shows on Google now. Chatwoot does not keep it.
export function useGooglePosts() {
  const { t } = useI18n();
  const { run, isPending } = useAbortableRequest();

  const posts = ref([]);
  const nextPageToken = ref(null);
  const isFirstLoad = ref(true);
  const loadError = ref('');
  let profileId = null;

  const read = async pageToken => {
    const response = await run(signal =>
      GoogleBusinessAPI.getPosts(profileId, { pageToken, signal })
    );
    if (!response) return false;
    const { payload, meta } = response.data;
    posts.value = pageToken ? [...posts.value, ...payload] : payload;
    nextPageToken.value = meta.next_page_token;
    return true;
  };
  const textOf = error => errorText(error, t('SOCIAL_MEDIA.POSTS.LOAD_ERROR'));

  const load = async id => {
    profileId = id;
    posts.value = [];
    nextPageToken.value = null;
    isFirstLoad.value = true;
    loadError.value = '';
    try {
      if (!(await read())) return;
    } catch (error) {
      loadError.value = textOf(error);
    }
    isFirstLoad.value = false;
  };

  const loadMore = async () => {
    try {
      await read(nextPageToken.value);
    } catch (error) {
      useAlert(textOf(error));
    }
  };

  return {
    posts,
    isFirstLoad,
    loadError,
    isLoadingMore: isPending,
    hasMore: computed(() => Boolean(nextPageToken.value)),
    load,
    loadMore,
  };
}
