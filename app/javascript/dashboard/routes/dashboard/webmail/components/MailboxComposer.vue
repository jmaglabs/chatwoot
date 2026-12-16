<script setup>
import { computed, reactive, ref, useId, useTemplateRef, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import {
  appendSignature,
  removeSignature,
} from 'dashboard/helper/editorHelper';
import WebmailAPI from 'dashboard/api/webmail';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import MessageEditor from 'dashboard/components-next/NewConversation/components/MessageEditor.vue';
import AttachmentPreviews from 'dashboard/components-next/NewConversation/components/AttachmentPreviews.vue';
import MailboxRecipientFields from './MailboxRecipientFields.vue';
import MailboxComposerActions from './MailboxComposerActions.vue';
import { useComposerAttachments } from '../composables/useComposerAttachments';
import { serverErrorMessage } from '../helpers/errors';
import { parseEmailList } from '../helpers/recipients';
import { composeRoute, listRoute, threadRoute } from '../helpers/folders';

// New email form of the mailbox (route webmail/compose). The message is
// markdown; the server turns it into the HTML email.
const props = defineProps({
  accountId: { type: Number, required: true },
  // Account picked in the switcher. It only decides where to go afterwards:
  // the sender ("De") always starts empty, the agent picks it.
  inboxId: { type: Number, default: null },
  // Email accounts the agent can send from (webmail/getAccounts).
  accounts: { type: Array, default: () => [] },
  // Saved draft to continue (?draft=).
  draftId: { type: Number, default: null },
});

// changed: a draft was saved or deleted, or the email went out.
const emit = defineEmits(['changed']);

// Matches the subject limit of the compose API.
const MAX_SUBJECT_LENGTH = 998;

const { t } = useI18n();
const router = useRouter();
const messageSignature = useMapGetter('getMessageSignature');
const { fetchSignatureFlagFromUISettings } = useUISettings();

const sendWithSignature = computed(() =>
  Boolean(fetchSignatureFlagFromUISettings(INBOX_TYPES.EMAIL))
);

const subjectId = useId();

const fromInboxId = ref('');
const toEmails = ref([]);
const ccEmails = ref([]);
const bccEmails = ref([]);
const subject = ref('');
const content = ref('');
const currentDraftId = ref(null);
const isLoadingDraft = ref(false);
const isSending = ref(false);
const isSavingDraft = ref(false);
// Remounts the fields and the editor when another draft is opened.
const formKey = ref(0);
const errors = reactive({ from: '', to: '', subject: '', content: '' });

const {
  attachments,
  acceptedTypes,
  addFiles,
  setAttachments,
  clear: clearAttachments,
  uploadedFiles,
} = useComposerAttachments();

const fromOptions = computed(() =>
  props.accounts.map(account => ({
    value: account.id,
    label: account.email ? `${account.name} <${account.email}>` : account.name,
  }))
);

const isKnownInbox = inboxId =>
  props.accounts.some(account => account.id === inboxId);

const startingContent = () => {
  if (!sendWithSignature.value || !messageSignature.value) return '';
  return appendSignature('', messageSignature.value, INBOX_TYPES.EMAIL);
};

const fillForm = (draft = null) => {
  const draftInbox = draft?.inbox_id;
  fromInboxId.value = draftInbox && isKnownInbox(draftInbox) ? draftInbox : '';
  toEmails.value = parseEmailList(draft?.to_emails);
  ccEmails.value = parseEmailList(draft?.cc_emails);
  bccEmails.value = parseEmailList(draft?.bcc_emails);
  subject.value = draft?.subject || '';
  content.value = draft ? draft.content || '' : startingContent();
  currentDraftId.value = draft?.id || null;
  clearAttachments();
  Object.keys(errors).forEach(key => {
    errors[key] = '';
  });
  formKey.value += 1;
};

const backRoute = () =>
  listRoute({
    accountId: props.accountId,
    folder: currentDraftId.value ? 'drafts' : null,
    inboxId: props.inboxId,
  });

// Back to where the agent came from, like closing a compose window.
const leave = () => {
  if (window.history.state?.back) router.back();
  else router.push(backRoute());
};

const loadDraft = async draftId => {
  isLoadingDraft.value = true;
  try {
    const { data: draft } = await WebmailAPI.getDraft(draftId);
    if (draftId !== props.draftId) return;
    if (draft.mode !== 'new' && draft.conversation_id) {
      // Replies and forwards are continued inside their thread.
      router.replace(
        threadRoute({
          accountId: props.accountId,
          folder: 'drafts',
          threadId: draft.conversation_id,
          inboxId: props.inboxId,
          draftId,
        })
      );
      return;
    }
    fillForm(draft);
  } catch (error) {
    if (draftId !== props.draftId) return;
    useAlert(t('WEBMAIL.COMPOSER.DRAFT_LOAD_ERROR'));
    fillForm();
    router.replace(
      composeRoute({ accountId: props.accountId, inboxId: props.inboxId })
    );
  } finally {
    if (draftId === props.draftId) isLoadingDraft.value = false;
  }
};

watch(
  () => props.draftId,
  draftId => {
    // Saving a new draft puts its id in the URL: the form already has it.
    if (draftId && draftId === currentDraftId.value) return;
    if (draftId) loadDraft(draftId);
    else if (currentDraftId.value || !formKey.value) fillForm();
  },
  { immediate: true }
);

watch(fromInboxId, value => {
  if (value) errors.from = '';
});
watch(
  () => toEmails.value.length,
  count => {
    if (count) errors.to = '';
  }
);
watch(subject, value => {
  if (value.trim()) errors.subject = '';
});
watch([content, () => attachments.value.length], () => {
  errors.content = '';
});

const writtenText = () => {
  const text = messageSignature.value
    ? removeSignature(content.value, messageSignature.value, INBOX_TYPES.EMAIL)
    : content.value;
  return text.trim();
};

const validate = () => {
  errors.from = fromInboxId.value ? '' : t('WEBMAIL.COMPOSER.ERRORS.FROM');
  errors.to = toEmails.value.length ? '' : t('WEBMAIL.COMPOSER.ERRORS.TO');
  errors.subject = subject.value.trim()
    ? ''
    : t('WEBMAIL.COMPOSER.ERRORS.SUBJECT');
  const hasContent = Boolean(writtenText()) || attachments.value.length > 0;
  errors.content = hasContent ? '' : t('WEBMAIL.COMPOSER.ERRORS.CONTENT');
  return Object.values(errors).every(message => !message);
};

const send = async () => {
  if (isSending.value || !validate()) return;

  isSending.value = true;
  try {
    const { data } = await WebmailAPI.compose({
      inboxId: fromInboxId.value,
      toEmails: toEmails.value,
      ccEmails: ccEmails.value,
      bccEmails: bccEmails.value,
      subject: subject.value.trim(),
      content: content.value,
      files: uploadedFiles.value,
      // The server deletes the draft once the email is created.
      draftId: currentDraftId.value || undefined,
    });
    useAlert(t('WEBMAIL.COMPOSER.SENT'));
    emit('changed', { action: 'compose', ids: [data.id] });
    router.replace(
      threadRoute({
        accountId: props.accountId,
        folder: 'sent',
        threadId: data.id,
        inboxId: props.inboxId,
      })
    );
  } catch (error) {
    useAlert(serverErrorMessage(error, t('WEBMAIL.COMPOSER.SEND_ERROR')));
  } finally {
    isSending.value = false;
  }
};

const saveDraft = async () => {
  if (isSavingDraft.value) return;

  isSavingDraft.value = true;
  const data = {
    mode: 'new',
    inboxId: fromInboxId.value || null,
    toEmails: toEmails.value,
    ccEmails: ccEmails.value,
    bccEmails: bccEmails.value,
    subject: subject.value,
    content: content.value,
  };
  try {
    const { data: saved } = currentDraftId.value
      ? await WebmailAPI.updateDraft(currentDraftId.value, data)
      : await WebmailAPI.createDraft(data);
    const isNew = currentDraftId.value !== saved.id;
    currentDraftId.value = saved.id;
    const savedText = t('WEBMAIL.COMPOSER.DRAFT_SAVED');
    useAlert(
      uploadedFiles.value.length
        ? `${savedText}. ${t('WEBMAIL.COMPOSER.DRAFT_NO_ATTACHMENTS')}`
        : savedText
    );
    emit('changed', { action: 'draft', ids: [] });
    if (isNew) {
      router.replace(
        composeRoute({
          accountId: props.accountId,
          inboxId: props.inboxId,
          draftId: saved.id,
        })
      );
    }
  } catch (error) {
    useAlert(serverErrorMessage(error, t('WEBMAIL.COMPOSER.DRAFT_ERROR')));
  } finally {
    isSavingDraft.value = false;
  }
};

const discardDialog = useTemplateRef('discardDialog');
const isDiscarding = ref(false);

const discard = async () => {
  isDiscarding.value = true;
  try {
    await WebmailAPI.deleteDraft(currentDraftId.value);
    discardDialog.value?.close();
    useAlert(t('WEBMAIL.DRAFTS.DELETED'));
    emit('changed', { action: 'draft', ids: [] });
    router.push(backRoute());
  } catch (error) {
    useAlert(serverErrorMessage(error, t('WEBMAIL.COMPOSER.DISCARD_ERROR')));
  } finally {
    isDiscarding.value = false;
  }
};

// A saved draft is deleted on discard, so that asks first. Without a draft
// the form is just closed.
const requestDiscard = () => {
  if (currentDraftId.value) discardDialog.value?.open();
  else leave();
};
</script>

<template>
  <section
    class="flex min-h-0 min-w-0 flex-1 flex-col"
    :aria-label="t('WEBMAIL.COMPOSER.NEW_TITLE')"
    data-test="composer"
  >
    <div
      class="flex h-12 flex-shrink-0 items-center gap-2 border-b border-n-weak px-1 md:px-2"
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
        data-test="composer-back"
        @click="leave"
      />
      <h1 class="text-base font-medium text-n-slate-12">
        {{ t('WEBMAIL.COMPOSER.NEW_TITLE') }}
      </h1>
    </div>

    <div class="min-h-0 flex-1 overflow-y-auto">
      <div
        v-if="isLoadingDraft"
        class="mx-auto flex w-full max-w-4xl animate-pulse flex-col gap-3 px-3 py-6 md:px-6"
        role="status"
        aria-busy="true"
        :aria-label="t('WEBMAIL.THREAD.LOADING')"
        data-test="composer-loading"
      >
        <span class="h-9 w-1/2 rounded-lg bg-n-alpha-2" />
        <span class="h-9 w-full rounded-lg bg-n-alpha-1" />
        <span class="h-48 w-full rounded-xl bg-n-alpha-1" />
      </div>
      <form
        v-else
        :key="formKey"
        class="mx-auto my-4 flex w-full max-w-4xl flex-col rounded-xl border border-n-weak bg-n-solid-1 md:my-6"
        novalidate
        data-test="composer-form"
        @submit.prevent
      >
        <div class="flex flex-col gap-1 border-b border-n-weak px-4 py-3">
          <div class="flex items-center gap-3">
            <span class="text-sm font-medium text-n-slate-11">
              {{ t('WEBMAIL.COMPOSER.FROM') }}
            </span>
            <Select
              v-model="fromInboxId"
              :options="fromOptions"
              :placeholder="t('WEBMAIL.COMPOSER.FROM_PLACEHOLDER')"
              :aria-label="t('WEBMAIL.COMPOSER.FROM')"
              :error="errors.from"
              class="min-w-0 max-w-full"
              data-test="composer-from"
            />
          </div>
          <p
            v-if="errors.from"
            class="text-xs text-n-ruby-11"
            role="alert"
            data-test="from-error"
          >
            {{ errors.from }}
          </p>
        </div>
        <MailboxRecipientFields
          v-model:to="toEmails"
          v-model:cc="ccEmails"
          v-model:bcc="bccEmails"
          :to-error="errors.to"
          class="border-b border-n-weak"
        />
        <div class="flex flex-col gap-1 border-b border-n-weak px-4 py-3">
          <div class="flex items-center gap-3">
            <label
              :for="subjectId"
              class="mb-0 text-sm font-medium text-n-slate-11"
            >
              {{ t('WEBMAIL.COMPOSER.SUBJECT') }}
            </label>
            <input
              :id="subjectId"
              v-model="subject"
              type="text"
              :maxlength="MAX_SUBJECT_LENGTH"
              :placeholder="t('WEBMAIL.COMPOSER.SUBJECT_PLACEHOLDER')"
              :aria-invalid="Boolean(errors.subject)"
              class="reset-base !mb-0 h-6 w-full min-w-0 border-0 bg-transparent text-sm text-n-slate-12 outline-none placeholder:text-n-slate-10"
              data-test="composer-subject"
            />
          </div>
          <p
            v-if="errors.subject"
            class="text-xs text-n-ruby-11"
            role="alert"
            data-test="subject-error"
          >
            {{ errors.subject }}
          </p>
        </div>
        <MessageEditor
          v-model="content"
          :placeholder="t('WEBMAIL.COMPOSER.MESSAGE_PLACEHOLDER')"
          :has-errors="Boolean(errors.content)"
          :message-signature="messageSignature"
          :send-with-signature="sendWithSignature"
          :channel-type="INBOX_TYPES.EMAIL"
        />
        <p
          v-if="errors.content"
          class="px-4 pb-2 text-xs text-n-ruby-11"
          role="alert"
          data-test="content-error"
        >
          {{ errors.content }}
        </p>
        <AttachmentPreviews
          v-if="attachments.length"
          :attachments="attachments"
          class="border-t border-n-weak"
          @update:attachments="setAttachments"
        />
        <MailboxComposerActions
          class="border-t border-n-weak"
          :accepted-types="acceptedTypes"
          :is-sending="isSending"
          :is-saving-draft="isSavingDraft"
          @attach="addFiles"
          @discard="requestDiscard"
          @save-draft="saveDraft"
          @send="send"
        />
      </form>
    </div>

    <Dialog
      ref="discardDialog"
      type="edit"
      :title="t('WEBMAIL.COMPOSER.DISCARD_TITLE')"
      :description="t('WEBMAIL.COMPOSER.DISCARD_DESCRIPTION')"
      :confirm-button-label="t('WEBMAIL.COMPOSER.DISCARD_CONFIRM')"
      :is-loading="isDiscarding"
      @confirm="discard"
    />
  </section>
</template>
