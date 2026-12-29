<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { usePolicy } from 'dashboard/composables/usePolicy';
import WebmailAPI from 'dashboard/api/webmail';
import { downloadBlob } from 'dashboard/helper/downloadHelper';
import Button from 'dashboard/components-next/button/Button.vue';
import MailboxMessageCard from './MailboxMessageCard.vue';
import { listRoute, replyRoute } from '../helpers/folders';
import { REPLY_MODES } from '../helpers/recipients';
import { blobErrorMessage, serverErrorMessage } from '../helpers/errors';

const props = defineProps({
  accountId: { type: Number, required: true },
  // Email account (inbox) the folder belongs to.
  account: { type: Object, required: true },
  folderId: { type: String, required: true },
  messageId: { type: String, required: true },
  // List to go back to.
  page: { type: Number, default: 1 },
  query: { type: String, default: '' },
});

// The email became a conversation.
const emit = defineEmits(['changed']);

const { t } = useI18n();
const { can } = usePolicy();
const router = useRouter();

const message = ref(null);
const canOpen = ref(false);
const isLoading = ref(false);
const errorMessage = ref('');
const isOpening = ref(false);
const downloadingIndex = ref(null);
let latestRequest = 0;

const target = computed(() => ({
  inboxId: props.account.id,
  folderId: props.folderId,
  messageId: props.messageId,
}));

const load = async () => {
  latestRequest += 1;
  const request = latestRequest;
  message.value = null;
  isLoading.value = true;
  errorMessage.value = '';
  try {
    const { data } = await WebmailAPI.getRemoteMessage(target.value);
    if (request !== latestRequest) return;
    message.value = data.payload;
    canOpen.value = data.meta.can_open;
  } catch (error) {
    if (request !== latestRequest) return;
    errorMessage.value = serverErrorMessage(
      error,
      t('WEBMAIL.REMOTE.MESSAGE_ERROR')
    );
  } finally {
    if (request === latestRequest) isLoading.value = false;
  }
};

watch(() => [props.account.id, props.folderId, props.messageId], load, {
  immediate: true,
});

const goBack = () =>
  router.push(
    listRoute({
      accountId: props.accountId,
      remoteFolderId: props.folderId,
      inboxId: props.account.id,
      page: props.page,
      query: props.query,
    })
  );

const subject = computed(
  () =>
    message.value?.content_attributes.email.subject?.trim() ||
    t('WEBMAIL.LIST.NO_SUBJECT')
);

const cardThread = computed(() => ({
  inbox_email: props.account.email,
  inbox_name: props.account.name,
}));

const canReply = computed(() => can('conversation_reply'));

const replyActions = [
  {
    mode: REPLY_MODES.REPLY,
    label: 'WEBMAIL.THREAD.REPLY',
    icon: 'i-lucide-reply',
  },
  {
    mode: REPLY_MODES.REPLY_ALL,
    label: 'WEBMAIL.THREAD.REPLY_ALL',
    icon: 'i-lucide-reply-all',
  },
  {
    mode: REPLY_MODES.FORWARD,
    label: 'WEBMAIL.THREAD.FORWARD',
    icon: 'i-lucide-forward',
  },
];

// The answer is written in the conversation of this email.
const reply = async ({ mode }) => {
  if (isOpening.value) return;
  isOpening.value = true;
  const request = latestRequest;
  try {
    const { data } = await WebmailAPI.openRemoteConversation(target.value);
    emit('changed');
    // Another email was opened meanwhile.
    if (request !== latestRequest) return;
    router.push(
      replyRoute({
        accountId: props.accountId,
        conversationId: data.conversation_id,
        inboxId: props.account.id,
        mode,
        messageId: data.message_id,
      })
    );
  } catch (error) {
    useAlert(serverErrorMessage(error, t('WEBMAIL.REMOTE.OPEN_ERROR')));
  } finally {
    isOpening.value = false;
  }
};

const download = async ({ index, name }) => {
  downloadingIndex.value = index;
  try {
    const { data } = await WebmailAPI.downloadRemoteAttachment({
      ...target.value,
      index,
    });
    downloadBlob(name, data);
  } catch (error) {
    useAlert(await blobErrorMessage(error, t('WEBMAIL.REMOTE.DOWNLOAD_ERROR')));
  } finally {
    downloadingIndex.value = null;
  }
};
</script>

<template>
  <section
    class="flex min-h-0 min-w-0 flex-1 flex-col"
    data-test="remote-message"
  >
    <div
      class="flex h-12 flex-shrink-0 items-center gap-1 border-b border-n-weak px-1 md:px-2"
    >
      <Button
        type="button"
        icon="i-lucide-arrow-left"
        variant="ghost"
        color="slate"
        size="sm"
        class="rtl:rotate-180"
        :aria-label="t('WEBMAIL.ACTIONS.BACK')"
        :title="t('WEBMAIL.ACTIONS.BACK')"
        data-test="remote-back"
        @click="goBack"
      />
    </div>

    <div class="min-h-0 flex-1 overflow-y-auto">
      <div
        v-if="isLoading"
        class="mx-auto flex w-full max-w-4xl animate-pulse flex-col gap-4 px-3 py-6 md:px-6"
        :aria-label="t('WEBMAIL.THREAD.LOADING')"
        aria-busy="true"
        role="status"
        data-test="remote-message-loading"
      >
        <span class="h-6 w-2/3 rounded bg-n-alpha-2" />
        <span class="h-4 w-1/3 rounded bg-n-alpha-1" />
        <span class="h-40 w-full rounded-xl bg-n-alpha-1" />
      </div>
      <div
        v-else-if="errorMessage"
        class="flex flex-col items-center gap-3 px-6 py-16 text-center"
        role="alert"
        data-test="remote-message-error"
      >
        <span class="i-lucide-circle-alert size-6 text-n-ruby-9" />
        <p class="max-w-md text-sm text-n-slate-12">{{ errorMessage }}</p>
        <Button
          type="button"
          :label="t('WEBMAIL.LIST.TRY_AGAIN')"
          variant="faded"
          color="slate"
          size="sm"
          data-test="remote-message-retry"
          @click="load"
        />
      </div>
      <article
        v-else-if="message"
        class="mx-auto flex w-full max-w-4xl flex-col gap-3 px-3 py-4 md:px-6"
      >
        <h1
          class="min-w-0 break-words text-xl font-medium text-n-slate-12"
          data-test="remote-message-subject"
        >
          {{ subject }}
        </h1>
        <MailboxMessageCard
          :message="message"
          :thread="cardThread"
          :repliable="canOpen && !isOpening"
          :downloading-index="downloadingIndex"
          @reply="reply"
          @download="download"
        />
        <template v-if="canReply">
          <div
            v-if="canOpen"
            class="flex flex-col gap-2 pt-1"
            data-test="remote-reply-buttons"
          >
            <div class="flex flex-wrap gap-2">
              <Button
                v-for="item in replyActions"
                :key="item.mode"
                type="button"
                :label="t(item.label)"
                :icon="item.icon"
                variant="outline"
                color="slate"
                size="sm"
                :disabled="isOpening"
                :data-test="`remote-${item.mode}`"
                @click="reply(item)"
              />
            </div>
            <p class="text-xs text-n-slate-11" aria-live="polite">
              {{
                isOpening
                  ? t('WEBMAIL.REMOTE.OPENING')
                  : t('WEBMAIL.REMOTE.REPLY_HINT')
              }}
            </p>
          </div>
          <p
            v-else
            class="text-sm text-n-slate-11"
            data-test="remote-cannot-reply"
          >
            {{ t('WEBMAIL.REMOTE.CANNOT_REPLY') }}
          </p>
        </template>
      </article>
    </div>
  </section>
</template>
