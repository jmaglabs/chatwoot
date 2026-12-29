import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import GoogleBusinessReviewsAPI from 'dashboard/api/googleBusinessReviews';

// The reviews the filters ask for. Every read brings again the pages already
// open, so the list never mixes old and new pages.
export function useGoogleReviews(filters) {
  const { t } = useI18n();
  const reading = useAbortableRequest();

  const reviews = ref([]);
  const profiles = ref([]);
  const openPages = ref(1);
  const nextPage = ref(null);
  const isLoading = ref(true);
  const error = ref('');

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
        : { reviews: [...found.values()], profiles: data.meta.profiles, next };
    };
    return readPage(1);
  };

  const refresh = async () => {
    try {
      const result = await reading.run(readPages);
      if (!result) return;
      reviews.value = result.reviews;
      profiles.value = result.profiles;
      nextPage.value = result.next;
      error.value = '';
      isLoading.value = false;
    } catch {
      error.value = t('GOOGLE_BUSINESS.REVIEWS.LOAD_ERROR');
      isLoading.value = false;
    }
  };

  const load = () => {
    reviews.value = [];
    openPages.value = 1;
    nextPage.value = null;
    error.value = '';
    isLoading.value = true;
    return refresh();
  };

  const loadMore = () => {
    openPages.value += 1;
    return refresh();
  };

  const replace = review => {
    reviews.value = reviews.value.map(item =>
      item.id === review.id ? review : item
    );
  };
  const drop = id => {
    reviews.value = reviews.value.filter(item => item.id !== id);
  };

  return {
    reviews,
    profiles,
    nextPage,
    isLoading,
    isReading: reading.isPending,
    error,
    load,
    refresh,
    loadMore,
    replace,
    drop,
  };
}
