<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import InstagramCommentsAPI from 'dashboard/api/instagramComments';

import Button from 'dashboard/components-next/button/Button.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import { errorText } from '../errors';

const props = defineProps({
  comment: { type: Object, required: true },
  isPrivate: { type: Boolean, default: false },
  // A reply to a reply: Instagram shows who it is for by the @ in the text.
  mention: { type: String, default: '' },
});
const emit = defineEmits(['sent', 'refused', 'cancel']);

const { t } = useI18n();
const { accountScopedRoute } = useAccount();

const text = ref(props.mention ? `@${props.mention} ` : '');
const isSending = ref(false);
const error = ref('');
const otherConversation = ref(null);

const canSend = computed(() => Boolean(text.value.trim()) && !isSending.value);
const copy = computed(() =>
  props.isPrivate
    ? {
        label: t('INSTAGRAM_COMMENTS.PRIVATE_REPLY.LABEL'),
        placeholder: t('INSTAGRAM_COMMENTS.PRIVATE_REPLY.PLACEHOLDER'),
        send: t('INSTAGRAM_COMMENTS.PRIVATE_REPLY.SEND'),
        success: t('INSTAGRAM_COMMENTS.PRIVATE_REPLY.SUCCESS'),
      }
    : {
        label: t('INSTAGRAM_COMMENTS.REPLY.LABEL'),
        placeholder: t('INSTAGRAM_COMMENTS.REPLY.PLACEHOLDER'),
        send: t('INSTAGRAM_COMMENTS.REPLY.SEND'),
        success: t('INSTAGRAM_COMMENTS.REPLY.SUCCESS'),
      }
);

const send = async () => {
  if (!canSend.value) return;
  isSending.value = true;
  error.value = '';
  otherConversation.value = null;
  try {
    const { data } = props.isPrivate
      ? await InstagramCommentsAPI.privateReply(props.comment.id, text.value)
      : await InstagramCommentsAPI.reply(props.comment.id, text.value);
    useAlert(copy.value.success);
    emit('sent', data);
  } catch (failure) {
    error.value = errorText(failure, t('INSTAGRAM_COMMENTS.ACTIONS.ERROR'));
    otherConversation.value = failure?.response?.data?.conversation_id;
    emit('refused', failure);
  } finally {
    isSending.value = false;
  }
};
</script>

<template>
  <form class="flex flex-col gap-2" @submit.prevent="send">
    <TextArea
      :id="`instagram-reply-${comment.id}`"
      v-model="text"
      :label="copy.label"
      :placeholder="copy.placeholder"
      auto-height
      autofocus
    />
    <p v-if="isPrivate" class="mb-0 text-xs text-n-slate-11">
      {{ t('INSTAGRAM_COMMENTS.PRIVATE_REPLY.HINT') }}
    </p>
    <p v-if="error" role="alert" class="mb-0 text-sm text-n-ruby-11">
      {{ error }}
      <RouterLink
        v-if="otherConversation"
        :to="
          accountScopedRoute('inbox_conversation', {
            conversation_id: otherConversation,
          })
        "
        class="font-medium text-n-blue-11 hover:underline"
      >
        {{ t('INSTAGRAM_COMMENTS.COMMENT.OPEN_CONVERSATION') }}
      </RouterLink>
    </p>
    <div class="flex flex-wrap gap-2">
      <Button
        type="submit"
        size="sm"
        :label="copy.send"
        :is-loading="isSending"
        :disabled="!canSend"
        data-testid="instagram-send"
      />
      <Button
        type="button"
        size="sm"
        variant="faded"
        color="slate"
        :label="t('INSTAGRAM_COMMENTS.ACTIONS.CANCEL')"
        :disabled="isSending"
        @click="emit('cancel')"
      />
    </div>
  </form>
</template>
