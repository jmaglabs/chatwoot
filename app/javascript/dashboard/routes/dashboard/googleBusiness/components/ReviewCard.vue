<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import LastActivity from 'dashboard/components-next/listing/LastActivity.vue';
import ReplyForm from './ReplyForm.vue';
import StarRating from './StarRating.vue';
import ReviewSuggestion from './ReviewSuggestion.vue';

const props = defineProps({
  review: { type: Object, required: true },
  // Which business it is about, when the account has more than one.
  showProfile: { type: Boolean, default: false },
  canReply: { type: Boolean, default: false },
  // To edit and delete an answer that is already on Google.
  canManage: { type: Boolean, default: false },
  // To approve or refuse several suggestions at once.
  selectable: { type: Boolean, default: false },
  selected: { type: Boolean, default: false },
  // Several suggestions are going out.
  isGroupRunning: { type: Boolean, default: false },
});
// writing: whether the form is open.
const emit = defineEmits(['sent', 'changed', 'remove', 'writing', 'select']);

const { t } = useI18n();

const NEW = 'new';
const EDIT = 'edit';
const SUGGESTION = 'suggestion';
const openForm = ref('');
watch(openForm, form => emit('writing', Boolean(form)));

const reply = computed(() => props.review.reply);
const isRejected = computed(() => reply.value?.state === 'rejected');
const actions = computed(() => ({
  // What the AI wrote is approved, edited or refused instead.
  reply:
    props.canReply &&
    props.review.awaiting_reply &&
    !props.review.suggestion?.text,
  edit: props.canManage && !props.review.awaiting_reply,
  remove: props.canManage && Boolean(reply.value),
}));

// The form to edit already has the text of the reply, unless somebody changed it
// on Google in the meantime: then both are on the screen.
const editedText = ref('');
const openEdit = () => {
  editedText.value = reply.value?.text || '';
  openForm.value = EDIT;
};
const showsReply = computed(
  () =>
    Boolean(reply.value) &&
    (openForm.value !== EDIT || reply.value.text !== editedText.value)
);

const replyAuthor = computed(() => {
  if (reply.value?.by_ai) return t('GOOGLE_BUSINESS.REVIEWS.REPLY.BY_AI');
  return reply.value?.user_name
    ? t('GOOGLE_BUSINESS.REVIEWS.REPLY.BY', { name: reply.value.user_name })
    : t('GOOGLE_BUSINESS.REVIEWS.REPLY.TITLE');
});

const onSent = review => {
  openForm.value = '';
  emit('sent', review);
};
</script>

<template>
  <article
    class="flex flex-col min-w-0 gap-3 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
    data-testid="google-review"
  >
    <header class="flex flex-col min-w-0 gap-1.5">
      <div class="flex flex-wrap items-center min-w-0 gap-x-3 gap-y-1.5">
        <StarRating v-if="review.rating" :rating="review.rating" />
        <span
          class="min-w-0 text-sm font-medium break-words text-n-slate-12"
          data-testid="google-review-author"
        >
          {{ review.reviewer_name || t('GOOGLE_BUSINESS.REVIEWS.ANONYMOUS') }}
        </span>
        <LastActivity
          :time="review.reviewed_at"
          class="text-xs text-n-slate-11"
        />
        <span
          v-if="review.awaiting_reply"
          class="px-1.5 py-0.5 text-xs rounded-md"
          :class="
            review.negative
              ? 'bg-n-ruby-3 text-n-ruby-12'
              : 'bg-n-amber-3 text-n-amber-12'
          "
          data-testid="google-review-awaiting"
        >
          {{ t('GOOGLE_BUSINESS.REVIEWS.AWAITING') }}
        </span>
      </div>
      <p
        v-if="showProfile"
        class="mb-0 text-xs break-words text-n-slate-11"
        data-testid="google-review-profile"
      >
        {{ review.profile_title }}
      </p>
    </header>

    <p
      class="mb-0 text-sm break-words whitespace-pre-line"
      :class="review.comment ? 'text-n-slate-12' : 'text-n-slate-11'"
    >
      {{ review.comment || t('GOOGLE_BUSINESS.REVIEWS.NO_COMMENT') }}
    </p>

    <div
      v-if="showsReply"
      class="flex flex-col min-w-0 gap-1.5 p-3 rounded-lg bg-n-alpha-1"
      data-testid="google-review-reply"
    >
      <div class="flex flex-wrap items-center text-xs gap-x-2 gap-y-1">
        <span class="font-medium break-words text-n-slate-12">
          {{ replyAuthor }}
        </span>
        <LastActivity
          v-if="reply.at"
          :time="reply.at"
          class="text-n-slate-11"
        />
        <span
          v-if="reply.state === 'pending'"
          class="px-1.5 py-0.5 rounded-md bg-n-alpha-2 text-n-slate-11"
        >
          {{ t('GOOGLE_BUSINESS.REVIEWS.REPLY.PENDING') }}
        </span>
        <span
          v-else-if="isRejected"
          class="px-1.5 py-0.5 rounded-md bg-n-ruby-3 text-n-ruby-12"
        >
          {{ t('GOOGLE_BUSINESS.REVIEWS.REPLY.REJECTED') }}
        </span>
      </div>
      <p class="mb-0 text-sm break-words whitespace-pre-line text-n-slate-12">
        {{ reply.text }}
      </p>
      <p
        v-if="isRejected"
        class="mb-0 text-xs break-words text-n-ruby-12"
        data-testid="google-review-rejected"
      >
        {{
          reply.violation
            ? t('GOOGLE_BUSINESS.REVIEWS.REPLY.REJECTED_REASON', {
                reason: reply.violation,
              })
            : t('GOOGLE_BUSINESS.REVIEWS.REPLY.REJECTED_HINT')
        }}
      </p>
    </div>

    <ReviewSuggestion
      v-if="review.suggestion && openForm !== SUGGESTION"
      :review="review"
      :can-decide="canReply && !openForm"
      :selectable="selectable"
      :selected="selected"
      :is-group-running="isGroupRunning"
      @sent="emit('sent', $event)"
      @changed="emit('changed', $event)"
      @edit="openForm = SUGGESTION"
      @select="emit('select', $event)"
    />

    <ReplyForm
      v-if="openForm"
      :key="openForm"
      :review="review"
      :is-edit="openForm === EDIT"
      :is-suggestion="openForm === SUGGESTION"
      @sent="onSent"
      @changed="emit('changed', $event)"
      @cancel="openForm = ''"
    />
    <div
      v-else-if="actions.reply || actions.edit || actions.remove"
      class="flex flex-wrap gap-1 -ms-2"
    >
      <Button
        v-if="actions.reply"
        type="button"
        size="xs"
        variant="ghost"
        icon="i-lucide-reply"
        :label="
          isRejected
            ? t('GOOGLE_BUSINESS.REVIEWS.ACTIONS.REPLY_AGAIN')
            : t('GOOGLE_BUSINESS.REVIEWS.ACTIONS.REPLY')
        "
        data-testid="google-review-open-reply"
        @click="openForm = NEW"
      />
      <Button
        v-if="actions.edit"
        type="button"
        size="xs"
        variant="ghost"
        color="slate"
        icon="i-lucide-pencil"
        :label="t('GOOGLE_BUSINESS.REVIEWS.ACTIONS.EDIT')"
        data-testid="google-review-open-edit"
        @click="openEdit"
      />
      <Button
        v-if="actions.remove"
        type="button"
        size="xs"
        variant="ghost"
        color="ruby"
        icon="i-lucide-trash-2"
        :label="t('GOOGLE_BUSINESS.REVIEWS.ACTIONS.DELETE')"
        data-testid="google-review-open-delete"
        @click="emit('remove', review)"
      />
    </div>
  </article>
</template>
