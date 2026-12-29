<script setup>
// The public answer of the business to one review.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import GoogleBusinessReviewsAPI from 'dashboard/api/googleBusinessReviews';
import Button from 'dashboard/components-next/button/Button.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';

const props = defineProps({
  review: { type: Object, required: true },
  isEdit: { type: Boolean, default: false },
  // Starts from what the AI wrote; sending it approves the suggestion.
  isSuggestion: { type: Boolean, default: false },
});
// changed: the review as it is now on Google, or null when it left.
const emit = defineEmits(['sent', 'changed', 'cancel']);

// The limit of Google counts bytes: a letter with an accent takes two.
const MAX_BYTES = 4096;
const WARN_BELOW = 500;

const { t } = useI18n();

const startingText = () => {
  if (props.isEdit) return props.review.reply.text;
  return props.isSuggestion ? props.review.suggestion.text : '';
};
const text = ref(startingText());
// What the person was reading when they started to write.
const version = ref(props.review.version);
const isSending = ref(false);
const error = ref('');

const bytesLeft = computed(
  () => MAX_BYTES - new TextEncoder().encode(text.value.trim()).length
);
const canSend = computed(
  () => Boolean(text.value.trim()) && bytesLeft.value >= 0 && !isSending.value
);

const publish = answer => {
  const { id, suggestion } = props.review;
  if (props.isEdit) return GoogleBusinessReviewsAPI.editReply(id, answer);
  // Somebody may have refused the suggestion while this was being written.
  return props.isSuggestion && suggestion
    ? GoogleBusinessReviewsAPI.approveSuggestion(id, answer)
    : GoogleBusinessReviewsAPI.reply(id, answer);
};

const send = async () => {
  if (!canSend.value) return;
  isSending.value = true;
  error.value = '';
  const answer = { text: text.value.trim(), version: version.value };
  try {
    const { data } = await publish(answer);
    useAlert(t('GOOGLE_BUSINESS.REVIEWS.REPLY.SENT'));
    emit('sent', data);
  } catch (failure) {
    const { message, review } = failure?.response?.data || {};
    error.value = message || t('GOOGLE_BUSINESS.REVIEWS.REPLY.UNKNOWN_ERROR');
    if (review) version.value = review.version;
    if (review !== undefined) emit('changed', { review, message });
  } finally {
    isSending.value = false;
  }
};
</script>

<template>
  <form
    class="flex flex-col min-w-0 gap-2"
    data-testid="google-review-form"
    @submit.prevent="send"
  >
    <TextArea
      :id="`google-review-reply-${review.id}`"
      v-model="text"
      :label="t('GOOGLE_BUSINESS.REVIEWS.REPLY.LABEL')"
      :placeholder="t('GOOGLE_BUSINESS.REVIEWS.REPLY.PLACEHOLDER')"
      :disabled="isSending"
      auto-height
      autofocus
    />
    <p class="mb-0 text-xs break-words text-n-slate-11">
      {{ t('GOOGLE_BUSINESS.REVIEWS.REPLY.HINT') }}
    </p>
    <p
      v-if="bytesLeft < WARN_BELOW"
      role="status"
      class="mb-0 text-xs break-words"
      :class="bytesLeft < 0 ? 'text-n-ruby-12' : 'text-n-amber-11'"
      data-testid="google-review-limit"
    >
      {{
        bytesLeft < 0
          ? t('GOOGLE_BUSINESS.REVIEWS.REPLY.TOO_LONG')
          : t('GOOGLE_BUSINESS.REVIEWS.REPLY.LEFT', { count: bytesLeft })
      }}
    </p>
    <p
      v-if="error"
      role="alert"
      class="mb-0 text-sm break-words text-n-ruby-12"
      data-testid="google-review-form-error"
    >
      {{ error }}
    </p>
    <div class="flex flex-wrap gap-2">
      <Button
        type="submit"
        size="sm"
        :label="t('GOOGLE_BUSINESS.REVIEWS.REPLY.SEND')"
        :is-loading="isSending"
        :disabled="!canSend"
        data-testid="google-review-send"
      />
      <Button
        type="button"
        size="sm"
        variant="faded"
        color="slate"
        :label="t('GOOGLE_BUSINESS.REVIEWS.REPLY.CANCEL')"
        :disabled="isSending"
        data-testid="google-review-cancel"
        @click="emit('cancel')"
      />
    </div>
  </form>
</template>
