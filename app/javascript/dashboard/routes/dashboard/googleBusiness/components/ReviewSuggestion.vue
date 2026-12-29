<script setup>
// What the AI wrote for one review, until somebody decides.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import GoogleBusinessReviewsAPI from 'dashboard/api/googleBusinessReviews';
import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import { aiErrorLabel } from '../../settings/crmAi/helpers';

const props = defineProps({
  review: { type: Object, required: true },
  canDecide: { type: Boolean, default: false },
  selectable: { type: Boolean, default: false },
  selected: { type: Boolean, default: false },
  isGroupRunning: { type: Boolean, default: false },
});
// changed: the review as it is now on Google, or null when it left.
const emit = defineEmits(['sent', 'changed', 'edit', 'select']);

const { t } = useI18n();

const busy = ref('');
const error = ref('');

const suggestion = computed(() => props.review.suggestion);
const status = computed(() => suggestion.value.status);
const isWaiting = computed(() => status.value === 'waiting');
const isLocked = computed(() => Boolean(busy.value) || props.isGroupRunning);

const CATEGORIES = {
  positive: {
    label: () => t('GOOGLE_BUSINESS.REVIEWS.SUGGESTION.CATEGORY.POSITIVE'),
    color: 'bg-n-teal-3 text-n-teal-12',
  },
  criticism: {
    label: () => t('GOOGLE_BUSINESS.REVIEWS.SUGGESTION.CATEGORY.CRITICISM'),
    color: 'bg-n-amber-3 text-n-amber-12',
  },
  intolerance: {
    label: () => t('GOOGLE_BUSINESS.REVIEWS.SUGGESTION.CATEGORY.INTOLERANCE'),
    color: 'bg-n-ruby-3 text-n-ruby-12',
  },
  question: {
    label: () => t('GOOGLE_BUSINESS.REVIEWS.SUGGESTION.CATEGORY.QUESTION'),
    color: 'bg-n-blue-3 text-n-blue-12',
  },
};
const category = computed(() => CATEGORIES[suggestion.value.category]);

const title = computed(() => {
  if (status.value === 'failed')
    return t('GOOGLE_BUSINESS.REVIEWS.SUGGESTION.FAILED');
  return isWaiting.value
    ? t('GOOGLE_BUSINESS.REVIEWS.SUGGESTION.TITLE')
    : t('GOOGLE_BUSINESS.REVIEWS.SUGGESTION.UNCONFIRMED');
});
const note = computed(() => {
  if (status.value === 'unconfirmed')
    return t('GOOGLE_BUSINESS.REVIEWS.SUGGESTION.UNCONFIRMED_HINT');
  if (error.value) return error.value;
  const { error: reason, error_code: code } = suggestion.value;
  if (status.value === 'failed') return reason || aiErrorLabel(t, code);
  return reason
    ? t('GOOGLE_BUSINESS.REVIEWS.SUGGESTION.NOT_SENT', { reason })
    : '';
});

const decide = async (name, action, success) => {
  if (isLocked.value) return;
  busy.value = name;
  error.value = '';
  try {
    const { data } = await action();
    useAlert(success);
    emit('sent', data);
  } catch (failure) {
    const { message, review } = failure?.response?.data || {};
    error.value = message || t('GOOGLE_BUSINESS.REVIEWS.REPLY.UNKNOWN_ERROR');
    if (review !== undefined) emit('changed', { review, message });
  } finally {
    busy.value = '';
  }
};
const approve = () =>
  decide(
    'approve',
    () =>
      GoogleBusinessReviewsAPI.approveSuggestion(props.review.id, {
        text: suggestion.value.text,
        version: props.review.version,
      }),
    t('GOOGLE_BUSINESS.REVIEWS.REPLY.SENT')
  );
const refuse = () =>
  decide(
    'refuse',
    () => GoogleBusinessReviewsAPI.refuseSuggestion(props.review.id),
    t('GOOGLE_BUSINESS.REVIEWS.SUGGESTION.REFUSED')
  );
</script>

<template>
  <div
    class="flex flex-col min-w-0 gap-2 p-3 border border-dashed rounded-lg border-n-strong"
    data-testid="google-suggestion"
    :data-status="status"
  >
    <div class="flex flex-wrap items-center text-xs gap-x-2 gap-y-1">
      <label
        v-if="selectable && canDecide && isWaiting"
        class="flex items-center mb-0 cursor-pointer"
      >
        <Checkbox
          :model-value="selected"
          :disabled="isLocked"
          :label="
            t('GOOGLE_BUSINESS.REVIEWS.SUGGESTION.SELECT', {
              name:
                review.reviewer_name || t('GOOGLE_BUSINESS.REVIEWS.ANONYMOUS'),
            })
          "
          data-testid="google-suggestion-select"
          @update:model-value="value => emit('select', value)"
        />
      </label>
      <span
        aria-hidden="true"
        class="i-lucide-sparkles size-3.5 text-n-slate-11 shrink-0"
      />
      <span class="min-w-0 font-medium break-words text-n-slate-12">
        {{ title }}
      </span>
      <span
        v-if="category"
        class="px-1.5 py-0.5 rounded-md"
        :class="category.color"
        data-testid="google-suggestion-category"
      >
        {{ category.label() }}
      </span>
    </div>
    <p
      v-if="suggestion.text"
      class="mb-0 text-sm break-words whitespace-pre-line text-n-slate-12"
      data-testid="google-suggestion-text"
    >
      {{ suggestion.text }}
    </p>
    <p
      v-if="note"
      role="status"
      class="px-3 py-2 mb-0 text-xs break-words rounded-lg bg-n-amber-3 text-n-amber-12"
      data-testid="google-suggestion-note"
    >
      {{ note }}
    </p>
    <div v-if="canDecide" class="flex flex-wrap gap-2">
      <Button
        v-if="suggestion.text"
        type="button"
        size="sm"
        :label="
          isWaiting
            ? t('GOOGLE_BUSINESS.REVIEWS.SUGGESTION.APPROVE')
            : t('GOOGLE_BUSINESS.REVIEWS.SUGGESTION.PUBLISH_AGAIN')
        "
        :is-loading="busy === 'approve'"
        :disabled="isLocked"
        data-testid="google-suggestion-approve"
        @click="approve"
      />
      <Button
        v-if="suggestion.text"
        type="button"
        size="sm"
        variant="faded"
        color="slate"
        :label="t('GOOGLE_BUSINESS.REVIEWS.SUGGESTION.EDIT')"
        :disabled="isLocked"
        data-testid="google-suggestion-edit"
        @click="emit('edit')"
      />
      <Button
        type="button"
        size="sm"
        variant="ghost"
        color="slate"
        :label="
          isWaiting
            ? t('GOOGLE_BUSINESS.REVIEWS.SUGGESTION.REFUSE')
            : t('GOOGLE_BUSINESS.REVIEWS.SUGGESTION.DISMISS')
        "
        :is-loading="busy === 'refuse'"
        :disabled="isLocked"
        data-testid="google-suggestion-refuse"
        @click="refuse"
      />
    </div>
  </div>
</template>
