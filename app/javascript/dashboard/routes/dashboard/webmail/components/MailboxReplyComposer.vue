<script setup>
import { computed, reactive, ref, useTemplateRef, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { isValid, parseISO } from 'date-fns';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import {
  appendSignature,
  getReplyVariables,
  removeSignature,
  resolveVariablesInMessage,
} from 'dashboard/helper/editorHelper';
import {
  appendQuotedTextToMessage,
  buildQuotedEmailHeader,
  extractQuotedEmailText,
  formatQuotedEmailDate,
} from 'dashboard/helper/quotedEmailHelper';
import {
  buildForwardedEmailHtml,
  textToHtml,
} from 'dashboard/helper/forwardEmailHelper';
import MessageFormatter from 'shared/helpers/MessageFormatter';
import MessageApi from 'dashboard/api/inbox/message';
import WebmailAPI from 'dashboard/api/webmail';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import MessageEditor from 'dashboard/components-next/NewConversation/components/MessageEditor.vue';
import AttachmentPreviews from 'dashboard/components-next/NewConversation/components/AttachmentPreviews.vue';
import EditableEmailBody from 'dashboard/components-next/message/forward/EditableEmailBody.vue';
import QuotedEmailPreview from 'dashboard/components/widgets/conversation/QuotedEmailPreview.vue';
import MailboxRecipientFields from './MailboxRecipientFields.vue';
import MailboxComposerActions from './MailboxComposerActions.vue';
import { useComposerAttachments } from '../composables/useComposerAttachments';
import { serverErrorMessage } from '../helpers/errors';
import {
  REPLY_MODES,
  buildReplyRecipients,
  parseEmailList,
} from '../helpers/recipients';
import {
  attachmentName,
  messageRecipients,
  messageSender,
} from '../helpers/messageFormat';

// Inline reply, reply all and forward for the mailbox read view. The text is
// markdown; the server turns it into the HTML email, like the reply box.
const props = defineProps({
  thread: { type: Object, required: true },
  // Message being answered or forwarded.
  message: { type: Object, default: null },
  mode: { type: String, default: REPLY_MODES.REPLY },
  // Saved draft to continue (Webmail drafts API, snake_case).
  draft: { type: Object, default: null },
});

const emit = defineEmits(['sent', 'close']);

const MODE_DETAILS = {
  [REPLY_MODES.REPLY]: {
    title: 'WEBMAIL.COMPOSER.REPLY_TITLE',
    icon: 'i-lucide-reply',
  },
  [REPLY_MODES.REPLY_ALL]: {
    title: 'WEBMAIL.COMPOSER.REPLY_ALL_TITLE',
    icon: 'i-lucide-reply-all',
  },
  [REPLY_MODES.FORWARD]: {
    title: 'WEBMAIL.COMPOSER.FORWARD_TITLE',
    icon: 'i-lucide-forward',
  },
};

const { t } = useI18n();
const currentUser = useMapGetter('getCurrentUser');
const messageSignature = useMapGetter('getMessageSignature');
const { fetchSignatureFlagFromUISettings } = useUISettings();

const sendWithSignature = computed(() =>
  Boolean(fetchSignatureFlagFromUISettings(INBOX_TYPES.EMAIL))
);

const isForward = computed(() => props.mode === REPLY_MODES.FORWARD);
const details = computed(
  () => MODE_DETAILS[props.mode] || MODE_DETAILS[REPLY_MODES.REPLY]
);
const inbox = computed(() => ({
  id: props.thread.inbox_id,
  name: props.thread.inbox_name,
  email: props.thread.inbox_email,
}));

const variables = computed(() =>
  getReplyVariables({
    conversation: {
      id: props.thread.id,
      meta: { sender: props.thread.contact || {} },
    },
    contact: props.thread.contact || {},
    inbox: inbox.value,
    user: currentUser.value || {},
  })
);

const initialRecipients = () => {
  if (props.draft) {
    return {
      to: parseEmailList(props.draft.to_emails),
      cc: parseEmailList(props.draft.cc_emails),
      bcc: parseEmailList(props.draft.bcc_emails),
    };
  }
  return buildReplyRecipients({
    mode: props.mode,
    message: props.message,
    ownEmails: [props.thread.inbox_email].filter(Boolean),
    contactEmail: props.thread.contact?.email || '',
  });
};

const initialContent = () => {
  if (props.draft) return props.draft.content || '';
  if (!sendWithSignature.value || !messageSignature.value) return '';
  return appendSignature('', messageSignature.value, INBOX_TYPES.EMAIL);
};

const recipients = initialRecipients();
const toEmails = ref(recipients.to);
const ccEmails = ref(recipients.cc);
const bccEmails = ref(recipients.bcc);
const content = ref(initialContent());
const draftId = ref(props.draft?.id || null);
const isSending = ref(false);
const isSavingDraft = ref(false);
const errors = reactive({ to: '', content: '' });

const {
  attachments,
  acceptedTypes,
  addFiles,
  setAttachments,
  uploadedFiles,
  forwardedAttachmentIds,
} = useComposerAttachments();

// Quote of the answered email, added under the reply unless removed.
const isQuoteRemoved = ref(false);
const quotedText = computed(() =>
  isForward.value ? '' : extractQuotedEmailText(props.message)
);
const quotedHeader = computed(() =>
  buildQuotedEmailHeader(props.message, props.thread.contact, inbox.value)
);
const includeQuote = computed(
  () => !isQuoteRemoved.value && Boolean(quotedText.value)
);

// The forwarded email is built once: the agent can edit it before sending.
const buildForwardHtml = () => {
  const target = props.message || {};
  const email = target.content_attributes?.email || {};
  const date = parseISO(email.date ?? '');
  const sender = messageSender(target, props.thread);
  const originalTo = parseEmailList(email.to);

  return buildForwardedEmailHtml({
    labels: {
      title: t('FORWARD_EMAIL.HEADER_TITLE'),
      from: t('EMAIL_HEADER.FROM'),
      date: t('EMAIL_HEADER.DATE'),
      subject: t('EMAIL_HEADER.SUBJECT'),
      to: t('EMAIL_HEADER.TO'),
    },
    sender: { name: sender.name, email: sender.email },
    date: formatQuotedEmailDate(
      isValid(date) ? date : new Date(Number(target.created_at) * 1000)
    ),
    subject: email.subject || props.thread.subject || '',
    recipients: originalTo.length
      ? originalTo
      : messageRecipients(target, props.thread).to,
    bodyHtml:
      email.html_content?.full ||
      textToHtml(email.text_content?.full || target.content || ''),
  });
};

const forwardHtml = isForward.value ? buildForwardHtml() : '';
const bodyRef = useTemplateRef('bodyRef');

if (isForward.value) {
  setAttachments(
    (props.message?.attachments || []).map(attachment => ({
      forwardedAttachmentId: attachment.id,
      thumb: attachment.thumb_url || '',
      resource: {
        id: `forwarded-${attachment.id}`,
        name: attachmentName(attachment),
        type: attachment.file_type || '',
      },
    }))
  );
}

watch(
  () => toEmails.value.length,
  count => {
    if (count) errors.to = '';
  }
);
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
  errors.to = toEmails.value.length ? '' : t('WEBMAIL.COMPOSER.ERRORS.TO');
  const hasContent =
    isForward.value || Boolean(writtenText()) || attachments.value.length > 0;
  errors.content = hasContent ? '' : t('WEBMAIL.COMPOSER.ERRORS.CONTENT');
  return !errors.to && !errors.content;
};

const replyPayload = () => {
  const message = includeQuote.value
    ? appendQuotedTextToMessage(
        content.value,
        quotedText.value,
        quotedHeader.value
      )
    : content.value;
  return {
    message,
    // Tells the server whether the reply ends with the quote added here.
    contentAttributes: { email_quote_appended: message !== content.value },
  };
};

const forwardPayload = () => {
  const body = bodyRef.value?.getContent() || { html: '', text: '' };
  const note = resolveVariablesInMessage(content.value, variables.value) || '';
  const noteHtml = note.trim()
    ? new MessageFormatter(note).formattedMessage
    : '';
  return {
    message: [note.trim(), body.text].filter(Boolean).join('\n\n'),
    emailHtmlContent: `${noteHtml}${body.html}`,
    contentAttributes: { forwarded_message_id: props.message?.id },
    forwardedAttachmentIds: forwardedAttachmentIds.value,
  };
};

const send = async () => {
  if (isSending.value || !validate()) return;

  isSending.value = true;
  try {
    await MessageApi.create({
      conversationId: props.thread.id,
      private: false,
      toEmails: toEmails.value.join(','),
      ccEmails: ccEmails.value.join(','),
      bccEmails: bccEmails.value.join(','),
      files: uploadedFiles.value,
      ...(isForward.value ? forwardPayload() : replyPayload()),
    });
    if (draftId.value) {
      // The email went out; a leftover draft only adds noise.
      WebmailAPI.deleteDraft(draftId.value).catch(() => {});
    }
    useAlert(t('WEBMAIL.COMPOSER.SENT'));
    emit('sent');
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
    mode: props.mode,
    conversationId: props.thread.id,
    forwardedMessageId: isForward.value ? props.message?.id : undefined,
    toEmails: toEmails.value,
    ccEmails: ccEmails.value,
    bccEmails: bccEmails.value,
    content: content.value,
  };
  try {
    const { data: saved } = draftId.value
      ? await WebmailAPI.updateDraft(draftId.value, data)
      : await WebmailAPI.createDraft(data);
    draftId.value = saved.id;
    const savedText = t('WEBMAIL.COMPOSER.DRAFT_SAVED');
    useAlert(
      uploadedFiles.value.length
        ? `${savedText}. ${t('WEBMAIL.COMPOSER.DRAFT_NO_ATTACHMENTS')}`
        : savedText
    );
  } catch (error) {
    useAlert(serverErrorMessage(error, t('WEBMAIL.COMPOSER.DRAFT_ERROR')));
  } finally {
    isSavingDraft.value = false;
  }
};

const discardDialog = useTemplateRef('discardDialog');

const discard = async () => {
  if (draftId.value) {
    try {
      await WebmailAPI.deleteDraft(draftId.value);
    } catch (error) {
      useAlert(serverErrorMessage(error, t('WEBMAIL.COMPOSER.DISCARD_ERROR')));
      return;
    }
  }
  discardDialog.value?.close();
  emit('close', { discardedDraft: Boolean(draftId.value) });
};

// A saved draft is deleted on discard, so that asks first.
const requestDiscard = () => {
  if (draftId.value) {
    discardDialog.value?.open();
    return;
  }
  discard();
};
</script>

<template>
  <section
    class="flex flex-col rounded-xl border border-n-weak bg-n-solid-1"
    :aria-label="t(details.title)"
    data-test="reply-composer"
  >
    <header
      class="flex items-center gap-2 px-4 pt-3 text-sm font-medium text-n-slate-12"
    >
      <span
        class="size-4 text-n-slate-11"
        :class="details.icon"
        aria-hidden="true"
      />
      {{ t(details.title) }}
    </header>
    <MailboxRecipientFields
      v-model:to="toEmails"
      v-model:cc="ccEmails"
      v-model:bcc="bccEmails"
      :to-error="errors.to"
      class="border-b border-n-weak"
    />
    <MessageEditor
      v-model="content"
      :placeholder="
        isForward
          ? t('WEBMAIL.COMPOSER.FORWARD_NOTE_PLACEHOLDER')
          : t('WEBMAIL.COMPOSER.MESSAGE_PLACEHOLDER')
      "
      compact
      :has-errors="Boolean(errors.content)"
      :message-signature="messageSignature"
      :send-with-signature="sendWithSignature"
      :channel-type="INBOX_TYPES.EMAIL"
      :variables="variables"
    />
    <p
      v-if="errors.content"
      class="px-4 pb-2 text-xs text-n-ruby-11"
      role="alert"
      data-test="content-error"
    >
      {{ errors.content }}
    </p>
    <div v-if="isForward" class="px-4 pb-4" data-test="forward-body">
      <EditableEmailBody ref="bodyRef" :html="forwardHtml" />
    </div>
    <div v-else-if="includeQuote" class="px-4 pb-3" data-test="reply-quote">
      <QuotedEmailPreview
        :quoted-email-text="quotedText"
        :header="quotedHeader"
        @remove="isQuoteRemoved = true"
      />
    </div>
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
    <Dialog
      ref="discardDialog"
      type="edit"
      :title="t('WEBMAIL.COMPOSER.DISCARD_TITLE')"
      :description="t('WEBMAIL.COMPOSER.DISCARD_DESCRIPTION')"
      :confirm-button-label="t('WEBMAIL.COMPOSER.DISCARD_CONFIRM')"
      @confirm="discard"
    />
  </section>
</template>
