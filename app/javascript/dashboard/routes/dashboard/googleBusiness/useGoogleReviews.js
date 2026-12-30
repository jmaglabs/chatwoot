import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import GoogleBusinessReviewsAPI from 'dashboard/api/googleBusinessReviews';

// The reviews the filters ask for. Every read brings again the pages already
// open, so the list never mixes old and new pages.
export function useGoogleReviews(filters) {
  const { t } = useI18n();
  const reading = useAbortableRequest();

  const reviews = ref([]);
  const profiles = ref([]);
  // The ones the Google login does not see any more: their reviews are hidden.
  const lostProfiles = ref([]);
  // { active, waiting, problem }: the AI that writes answers.
  const ai = ref({});
  const openPages = ref(1);
  const nextPage = ref(null);
  const isLoading = ref(true);
  const error = ref('');
  // The reviews somebody is answering: they stay on the screen, with the text
  // being written, even when they no longer match the filters.
  const writing = new Set();
  const setWriting = (id, isWriting) =>
    isWriting ? writing.add(id) : writing.delete(id);

  const withWriting = found => {
    const list = [...found];
    reviews.value
      .filter(({ id }) => writing.has(id) && !found.some(r => r.id === id))
      .forEach(review => {
        const place = list.findIndex(r => r.updated_at < review.updated_at);
        list.splice(place < 0 ? list.length : place, 0, review);
      });
    return list;
  };

  const readPages = signal => {
    const found = new Map();
    const readPage = async page => {
      const { data } = await GoogleBusinessReviewsAPI.get({
        ...filters.value,
        page,
        signal,
      });
      data.payload.forEach(review => found.set(review.id, review));
      const next = data.meta.next_page;
      return next && next <= openPages.value
        ? readPage(next)
        : {
            reviews: [...found.values()],
            profiles: data.meta.profiles,
            lostProfiles: data.meta.lost_profiles || [],
            ai: data.meta.ai || {},
            next,
          };
    };
    return readPage(1);
  };

  // Whether it worked. What is on the screen stays when it did not.
  const refresh = async () => {
    try {
      const result = await reading.run(readPages);
      if (!result) return true;
      reviews.value = withWriting(result.reviews);
      profiles.value = result.profiles;
      lostProfiles.value = result.lostProfiles;
      ai.value = result.ai;
      nextPage.value = result.next;
      error.value = '';
      isLoading.value = false;
      return true;
    } catch {
      if (isLoading.value)
        error.value = t('GOOGLE_BUSINESS.REVIEWS.LOAD_ERROR');
      isLoading.value = false;
      return false;
    }
  };

  const load = () => {
    reviews.value = [];
    writing.clear();
    openPages.value = 1;
    nextPage.value = null;
    error.value = '';
    isLoading.value = true;
    return refresh();
  };

  const loadMore = async () => {
    const before = openPages.value;
    openPages.value = nextPage.value;
    if (await refresh()) return;
    openPages.value = before;
    useAlert(t('GOOGLE_BUSINESS.REVIEWS.LOAD_ERROR'));
  };

  const replace = review => {
    reviews.value = reviews.value.map(item =>
      item.id === review.id ? review : item
    );
    // A list asked for before this would bring the old one back.
    if (reading.isPending.value) refresh();
  };
  const drop = id => {
    writing.delete(id);
    reviews.value = reviews.value.filter(item => item.id !== id);
  };

  return {
    reviews,
    profiles,
    lostProfiles,
    ai,
    nextPage,
    isLoading,
    isReading: reading.isPending,
    error,
    load,
    refresh,
    loadMore,
    replace,
    drop,
    setWriting,
  };
}
