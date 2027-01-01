<script setup>
// Reviews on Google still without an answer, with the card of the Reviews page
// (the reply, the suggestion of the AI and the permissions are the same).
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { usePolicy } from 'dashboard/composables/usePolicy';
import GoogleBusinessReviewsAPI from 'dashboard/api/googleBusinessReviews';
import ReviewCard from '../../googleBusiness/components/ReviewCard.vue';

const emit = defineEmits(['count', 'failed']);

const SHOWN = 5;

const { t } = useI18n();
const { can } = usePolicy();

const reviews = ref([]);
const profileCount = ref(0);
const hasMore = ref(false);
const hasError = ref(false);

const report = () => emit('count', reviews.value.length, hasMore.value);

onMounted(async () => {
  try {
    const { data } = await GoogleBusinessReviewsAPI.get({
      status: 'awaiting',
    });
    reviews.value = data.payload;
    profileCount.value = data.meta.profiles.length;
    hasMore.value = Boolean(data.meta.next_page);
    report();
  } catch {
    hasError.value = true;
    emit('failed');
  }
});

const shown = computed(() => reviews.value.slice(0, SHOWN));
const drop = id => {
  reviews.value = reviews.value.filter(review => review.id !== id);
  report();
};
const replace = review => {
  if (!review.awaiting_reply) {
    drop(review.id);
    return;
  }
  reviews.value = reviews.value.map(item =>
    item.id === review.id ? review : item
  );
};
// It changed on Google while it was on the screen.
const onChanged = ({ review, message }, id) => {
  if (review) {
    replace(review);
    return;
  }
  useAlert(message);
  drop(id);
};
</script>

<template>
  <p v-if="hasError" role="alert" class="m-0 text-sm text-n-ruby-11">
    {{ t('NEEDS_YOU.LOAD_ERROR') }}
  </p>
  <div v-else class="flex flex-col min-w-0 gap-2">
    <ReviewCard
      v-for="review in shown"
      :key="review.id"
      :review="review"
      :show-profile="profileCount > 1"
      :can-reply="can('conversation_reply')"
      @sent="replace"
      @changed="change => onChanged(change, review.id)"
    />
  </div>
</template>
