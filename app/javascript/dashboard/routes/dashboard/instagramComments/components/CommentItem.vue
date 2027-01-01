<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { usePolicy } from 'dashboard/composables/usePolicy';

import Button from 'dashboard/components-next/button/Button.vue';
import LastActivity from 'dashboard/components-next/listing/LastActivity.vue';
import AiSuggestion from './AiSuggestion.vue';
import ReplyForm from './ReplyForm.vue';

const props = defineProps({
  comment: { type: Object, required: true },
  isReply: { type: Boolean, default: false },
  isBusy: { type: Boolean, default: false },
});
// update: the thread after an answer; refused: the error of one; hide, unhide
// and remove: asked by the person.
const emit = defineEmits(['update', 'refused', 'hide', 'unhide', 'remove']);

const { t } = useI18n();
const { accountScopedRoute } = useAccount();
const { can, checkPermissions } = usePolicy();

const PUBLIC = 'public';
const PRIVATE = 'private';
const openForm = ref('');
const toggleForm = form => {
  openForm.value = openForm.value === form ? '' : form;
};

const canAnswer = computed(() => can('conversation_reply'));
const isAdmin = computed(() => checkPermissions(['administrator']));
const actions = computed(() => {
  const { can: possible, hidden } = props.comment;
  return {
    reply: canAnswer.value && possible.reply,
    privateReply: canAnswer.value && possible.private_reply,
    hide: canAnswer.value && possible.hide && !hidden,
    unhide: canAnswer.value && possible.hide && hidden,
    remove: isAdmin.value && possible.delete,
  };
});

const onSent = thread => {
  openForm.value = '';
  emit('update', thread);
};
</script>

<template>
  <article class="flex flex-col min-w-0 gap-1.5" data-testid="comment">
    <header class="flex flex-wrap items-center text-xs gap-x-2 gap-y-1">
      <span
        v-if="comment.from_me"
        class="text-sm font-medium break-words text-n-slate-12"
      >
        {{ t('INSTAGRAM_COMMENTS.COMMENT.ME') }}
      </span>
      <a
        v-else-if="comment.profile_url"
        :href="comment.profile_url"
        target="_blank"
        rel="noopener noreferrer"
        class="text-sm font-medium break-all text-n-slate-12 hover:underline"
      >
        {{ `@${comment.username}` }}
      </a>
      <span v-else class="text-sm font-medium break-words text-n-slate-12">
        {{
          comment.username ||
          (comment.unnamed_by_facebook
            ? t('INSTAGRAM_COMMENTS.COMMENT.UNKNOWN_FACEBOOK')
            : t('INSTAGRAM_COMMENTS.COMMENT.UNKNOWN'))
        }}
      </span>
      <span v-if="comment.user_name" class="text-n-slate-11">
        {{ t('INSTAGRAM_COMMENTS.COMMENT.BY', { name: comment.user_name }) }}
      </span>
      <LastActivity :time="comment.commented_at" class="text-n-slate-11" />
      <span v-if="comment.like_count" class="text-n-slate-11">
        {{
          t(
            'INSTAGRAM_COMMENTS.COMMENT.LIKES',
            { count: comment.like_count },
            comment.like_count
          )
        }}
      </span>
      <span
        v-if="comment.needs_you"
        class="px-1.5 py-0.5 rounded-md bg-n-amber-3 text-n-amber-11"
        data-testid="comment-needs-you"
      >
        {{ t('INSTAGRAM_COMMENTS.COMMENT.NEEDS_YOU') }}
      </span>
      <span
        v-else-if="comment.awaiting_reply"
        class="px-1.5 py-0.5 rounded-md bg-n-amber-3 text-n-amber-11"
      >
        {{ t('INSTAGRAM_COMMENTS.COMMENT.AWAITING') }}
      </span>
      <span
        v-if="comment.hidden"
        class="px-1.5 py-0.5 rounded-md bg-n-alpha-2 text-n-slate-11"
      >
        {{ t('INSTAGRAM_COMMENTS.COMMENT.HIDDEN') }}
      </span>
      <span
        v-if="comment.live"
        class="px-1.5 py-0.5 rounded-md bg-n-alpha-2 text-n-slate-11"
      >
        {{ t('INSTAGRAM_COMMENTS.COMMENT.LIVE') }}
      </span>
      <span
        v-if="comment.ad"
        class="px-1.5 py-0.5 min-w-0 break-words rounded-md bg-n-alpha-2 text-n-slate-11"
        data-testid="comment-ad"
      >
        {{
          comment.ad.title
            ? t('INSTAGRAM_COMMENTS.COMMENT.AD_TITLE', {
                title: comment.ad.title,
              })
            : t('INSTAGRAM_COMMENTS.COMMENT.AD')
        }}
      </span>
    </header>
    <p
      class="mb-0 text-sm break-words whitespace-pre-line"
      :class="
        comment.text && !comment.hidden ? 'text-n-slate-12' : 'text-n-slate-11'
      "
    >
      {{ comment.text || t('INSTAGRAM_COMMENTS.COMMENT.NO_TEXT') }}
    </p>
    <p
      v-if="comment.private_replied_at"
      class="flex flex-wrap mb-0 text-xs gap-x-2 text-n-slate-11"
    >
      {{ t('INSTAGRAM_COMMENTS.COMMENT.PRIVATE_SENT') }}
      <RouterLink
        v-if="comment.conversation_id"
        :to="
          accountScopedRoute('inbox_conversation', {
            conversation_id: comment.conversation_id,
          })
        "
        class="font-medium text-n-blue-11 hover:underline"
      >
        {{ t('INSTAGRAM_COMMENTS.COMMENT.OPEN_CONVERSATION') }}
      </RouterLink>
    </p>
    <AiSuggestion
      v-if="comment.ai"
      :comment-id="comment.id"
      :ai="comment.ai"
      :can-decide="canAnswer"
      @decided="emit('update', $event)"
      @refused="emit('refused', $event)"
    />
    <div class="flex flex-wrap gap-1 -ms-2">
      <Button
        v-if="actions.reply"
        type="button"
        size="xs"
        variant="ghost"
        icon="i-lucide-reply"
        :label="t('INSTAGRAM_COMMENTS.ACTIONS.REPLY')"
        :aria-expanded="openForm === PUBLIC"
        data-testid="comment-reply"
        @click="toggleForm(PUBLIC)"
      />
      <Button
        v-if="actions.privateReply"
        type="button"
        size="xs"
        variant="ghost"
        color="slate"
        icon="i-lucide-send"
        :label="t('INSTAGRAM_COMMENTS.ACTIONS.PRIVATE_REPLY')"
        :aria-expanded="openForm === PRIVATE"
        data-testid="comment-private-reply"
        @click="toggleForm(PRIVATE)"
      />
      <Button
        v-if="actions.hide"
        type="button"
        size="xs"
        variant="ghost"
        color="slate"
        icon="i-lucide-eye-off"
        :label="t('INSTAGRAM_COMMENTS.ACTIONS.HIDE')"
        :disabled="isBusy"
        data-testid="comment-hide"
        @click="emit('hide', comment)"
      />
      <Button
        v-if="actions.unhide"
        type="button"
        size="xs"
        variant="ghost"
        color="slate"
        icon="i-lucide-eye"
        :label="t('INSTAGRAM_COMMENTS.ACTIONS.UNHIDE')"
        :disabled="isBusy"
        data-testid="comment-unhide"
        @click="emit('unhide', comment)"
      />
      <Button
        v-if="actions.remove"
        type="button"
        size="xs"
        variant="ghost"
        color="ruby"
        icon="i-lucide-trash-2"
        :label="t('INSTAGRAM_COMMENTS.ACTIONS.DELETE')"
        :disabled="isBusy"
        data-testid="comment-delete"
        @click="emit('remove', comment)"
      />
      <a
        v-if="comment.url"
        :href="comment.url"
        target="_blank"
        rel="noopener noreferrer"
        class="inline-flex items-center h-6 gap-1 px-2 text-xs font-medium rounded-lg text-n-slate-11 hover:bg-n-alpha-2"
        data-testid="comment-open-facebook"
      >
        <span class="i-lucide-external-link size-3.5" aria-hidden="true" />
        {{ t('INSTAGRAM_COMMENTS.COMMENT.OPEN_ON_FACEBOOK') }}
      </a>
    </div>
    <ReplyForm
      v-if="openForm"
      :key="openForm"
      :comment="comment"
      :is-private="openForm === PRIVATE"
      :mention="
        openForm === PUBLIC &&
        isReply &&
        !comment.from_me &&
        comment.profile_url
          ? comment.username
          : ''
      "
      @sent="onSent"
      @refused="emit('refused', $event)"
      @cancel="openForm = ''"
    />
  </article>
</template>
