<script setup>
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import InstagramCommentsAPI from 'dashboard/api/instagramComments';

import Button from 'dashboard/components-next/button/Button.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import { errorText } from '../errors';

// What the AI of an automation did with a comment: the reply it suggests, for
// someone to publish (changed or not) or discard, or why it left it to the team.
const props = defineProps({
  commentId: { type: Number, required: true },
  // { suggestion, sending, direct } or { note }
  ai: { type: Object, required: true },
  canDecide: { type: Boolean, default: false },
});
const emit = defineEmits(['decided', 'refused']);

const { t } = useI18n();
const text = ref(props.ai.suggestion || '');
const busy = ref('');
const error = ref('');

const decide = async (action, request, success) => {
  busy.value = action;
  error.value = '';
  try {
    const { data } = await request();
    useAlert(success(data));
    emit('decided', data);
  } catch (failure) {
    error.value = errorText(failure, t('INSTAGRAM_COMMENTS.ACTIONS.ERROR'));
    emit('refused', failure);
  } finally {
    busy.value = '';
  }
};
const publish = () =>
  decide(
    'publish',
    () => InstagramCommentsAPI.approveSuggestion(props.commentId, text.value),
    // Instagram, or the sending limits of the inbox, may ask to wait.
    thread =>
      thread.ai?.sending
        ? t('INSTAGRAM_COMMENTS.AI.SENDING')
        : t('INSTAGRAM_COMMENTS.REPLY.SUCCESS')
  );
const discard = () =>
  decide(
    'discard',
    () => InstagramCommentsAPI.discardSuggestion(props.commentId),
    () => t('INSTAGRAM_COMMENTS.AI.DISCARDED')
  );
</script>

<template>
  <p
    v-if="ai.note"
    class="flex items-start gap-1.5 mb-0 text-xs text-n-slate-11"
  >
    <span class="mt-0.5 i-lucide-sparkles size-3 shrink-0" />
    {{ ai.note }}
  </p>
  <form
    v-else
    class="flex flex-col gap-2 p-3 rounded-xl bg-n-alpha-2"
    data-testid="ai-suggestion"
    @submit.prevent="publish"
  >
    <TextArea
      v-if="canDecide && !ai.sending"
      :id="`instagram-suggestion-${commentId}`"
      v-model="text"
      :label="t('INSTAGRAM_COMMENTS.AI.SUGGESTION')"
      auto-height
    />
    <template v-else>
      <span class="text-sm font-medium text-n-slate-12">
        {{ t('INSTAGRAM_COMMENTS.AI.SUGGESTION') }}
      </span>
      <p class="mb-0 text-sm break-words whitespace-pre-line text-n-slate-12">
        {{ ai.suggestion }}
      </p>
    </template>
    <div v-if="ai.direct" class="flex flex-col gap-0.5 text-xs text-n-slate-11">
      <span class="font-medium">
        {{ t('INSTAGRAM_COMMENTS.AI.WITH_DIRECT') }}
      </span>
      <span class="break-words whitespace-pre-line">{{ ai.direct }}</span>
    </div>
    <p v-if="ai.sending" role="status" class="mb-0 text-xs text-n-amber-11">
      {{ t('INSTAGRAM_COMMENTS.AI.SENDING') }}
    </p>
    <p v-if="error" role="alert" class="mb-0 text-sm text-n-ruby-11">
      {{ error }}
    </p>
    <div v-if="canDecide && !ai.sending" class="flex flex-wrap gap-2">
      <Button
        type="submit"
        size="sm"
        :label="t('INSTAGRAM_COMMENTS.AI.PUBLISH')"
        :is-loading="busy === 'publish'"
        :disabled="Boolean(busy) || !text.trim()"
        data-testid="publish-suggestion"
      />
      <Button
        type="button"
        size="sm"
        variant="faded"
        color="slate"
        :label="t('INSTAGRAM_COMMENTS.AI.DISCARD')"
        :is-loading="busy === 'discard'"
        :disabled="Boolean(busy)"
        data-testid="discard-suggestion"
        @click="discard"
      />
    </div>
  </form>
</template>
