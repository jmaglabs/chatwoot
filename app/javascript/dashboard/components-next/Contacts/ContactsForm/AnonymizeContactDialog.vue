<script setup>
import { computed, onBeforeUnmount, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useStore } from 'dashboard/composables/store';
import LgpdAPI from 'dashboard/api/lgpd';

import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';

// "Anonimizar contato (LGPD)": shows what will change, asks the reason and
// the contact name typed again, then waits for the background work. Cannot
// be undone, so the confirm button stays off until the name matches.
const props = defineProps({
  contactId: { type: [Number, String], required: true },
});

const POLL_MS = 2000;
const MAX_REASON = 500;
const { t } = useI18n();

// Literal keys only: what the summary counts, in this order.
const PREVIEW_TEXTS = {
  conversations: n => t('LGPD.ANONYMIZE.COUNTS.CONVERSATIONS', { n }, n),
  messages: n => t('LGPD.ANONYMIZE.COUNTS.MESSAGES', { n }, n),
  attachments: n => t('LGPD.ANONYMIZE.COUNTS.ATTACHMENTS', { n }, n),
  calls: n => t('LGPD.ANONYMIZE.COUNTS.CALLS', { n }, n),
  recordings: n => t('LGPD.ANONYMIZE.COUNTS.RECORDINGS', { n }, n),
  notes: n => t('LGPD.ANONYMIZE.COUNTS.NOTES', { n }, n),
  tasks: n => t('LGPD.ANONYMIZE.COUNTS.TASKS', { n }, n),
  ai_memories: n => t('LGPD.ANONYMIZE.COUNTS.AI_MEMORIES', { n }, n),
  scheduled: n => t('LGPD.ANONYMIZE.COUNTS.SCHEDULED', { n }, n),
};
const ERROR_TEXTS = {
  already_anonymized: () => t('LGPD.ANONYMIZE.ERRORS.ALREADY_ANONYMIZED'),
  in_progress: () => t('LGPD.ANONYMIZE.ERRORS.IN_PROGRESS'),
  reason_required: () => t('LGPD.ANONYMIZE.ERRORS.REASON_REQUIRED'),
  confirmation_mismatch: () => t('LGPD.ANONYMIZE.ERRORS.CONFIRMATION_MISMATCH'),
  open_conversations: () => t('LGPD.ANONYMIZE.ERRORS.OPEN_CONVERSATIONS'),
};
const store = useStore();

const dialogRef = ref(null);
const isLoading = ref(false);
const isSending = ref(false);
const loadFailed = ref(false);
const data = ref(null);
const reason = ref('');
const confirmation = ref('');
const error = ref('');
let pollTimer = null;

// Same rule as the server: case and extra spaces do not count.
const normalize = value =>
  String(value || '')
    .normalize('NFC')
    .replace(/\s+/g, ' ')
    .trim()
    .toLowerCase();

const status = computed(() => data.value?.anonymization?.status || '');
const isWorking = computed(() => ['pending', 'running'].includes(status.value));
const isDone = computed(() => status.value === 'done');
const openConversations = computed(
  () => data.value?.preview?.open_conversations || 0
);
const contactName = computed(() => data.value?.contact_name || '');
const nameMatches = computed(
  () =>
    !!contactName.value &&
    normalize(confirmation.value) === normalize(contactName.value)
);
const canConfirm = computed(
  () =>
    !isSending.value &&
    !isWorking.value &&
    !isDone.value &&
    !loadFailed.value &&
    openConversations.value === 0 &&
    !!reason.value.trim() &&
    nameMatches.value
);
const previewItems = computed(() =>
  Object.keys(PREVIEW_TEXTS)
    .map(key => ({ key, count: data.value?.preview?.[key] || 0 }))
    .filter(item => item.count > 0)
    .map(item => ({ ...item, text: PREVIEW_TEXTS[item.key](item.count) }))
);

const stopPolling = () => {
  if (pollTimer) clearTimeout(pollTimer);
  pollTimer = null;
};

const finish = async () => {
  stopPolling();
  dialogRef.value?.close();
  useAlert(t('LGPD.ANONYMIZE.DONE'));
  try {
    await store.dispatch('contacts/show', { id: props.contactId });
  } catch (_) {
    // The page shows the old values until the next reload.
  }
};

const load = async () => {
  try {
    const response = await LgpdAPI.getContactAnonymization(props.contactId);
    data.value = response.data;
    loadFailed.value = false;
  } catch (_) {
    loadFailed.value = true;
  }
};

const poll = () => {
  stopPolling();
  pollTimer = setTimeout(async () => {
    await load();
    if (isDone.value) {
      await finish();
    } else if (isWorking.value) {
      poll();
    }
  }, POLL_MS);
};

const open = async () => {
  reason.value = '';
  confirmation.value = '';
  error.value = '';
  data.value = null;
  isLoading.value = true;
  dialogRef.value?.open();
  await load();
  isLoading.value = false;
  if (isWorking.value) poll();
};

const errorMessage = failure => {
  const code = failure?.response?.data?.error;
  return ERROR_TEXTS[code]?.() || t('LGPD.ANONYMIZE.ERRORS.GENERIC');
};

const confirm = async () => {
  if (!canConfirm.value) return;
  isSending.value = true;
  error.value = '';
  try {
    const response = await LgpdAPI.anonymizeContact(props.contactId, {
      reason: reason.value.trim().slice(0, MAX_REASON),
      confirmation: confirmation.value,
    });
    data.value = response.data;
    poll();
  } catch (failure) {
    error.value = errorMessage(failure);
  } finally {
    isSending.value = false;
  }
};

onBeforeUnmount(stopPolling);

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialogRef"
    type="alert"
    :title="t('LGPD.ANONYMIZE.DIALOG_TITLE')"
    :description="t('LGPD.ANONYMIZE.DIALOG_DESCRIPTION')"
    :confirm-button-label="t('LGPD.ANONYMIZE.CONFIRM')"
    :is-loading="isSending || isWorking"
    :disable-confirm-button="!canConfirm"
    :show-confirm-button="!isDone"
    overflow-y-auto
    @confirm="confirm"
    @close="stopPolling"
  >
    <div class="flex min-w-0 flex-col gap-4" data-testid="lgpd-anonymize">
      <div
        v-if="isLoading"
        class="flex items-center gap-2 text-sm text-n-slate-11"
      >
        <Spinner />
        {{ t('LGPD.ANONYMIZE.LOADING') }}
      </div>
      <p
        v-else-if="loadFailed"
        role="alert"
        class="m-0 text-sm text-n-ruby-11"
        data-testid="lgpd-anonymize-load-error"
      >
        {{ t('LGPD.ANONYMIZE.LOAD_ERROR') }}
      </p>
      <p
        v-else-if="isDone"
        role="status"
        class="m-0 text-sm text-n-slate-12"
        data-testid="lgpd-anonymize-done"
      >
        {{ t('LGPD.ANONYMIZE.ALREADY_DONE') }}
      </p>
      <div
        v-else-if="isWorking"
        role="status"
        class="flex items-center gap-2 text-sm text-n-slate-12"
        data-testid="lgpd-anonymize-working"
      >
        <Spinner />
        {{ t('LGPD.ANONYMIZE.WORKING') }}
      </div>
      <template v-else>
        <div
          v-if="openConversations > 0"
          role="alert"
          class="rounded-lg bg-n-amber-3 px-3 py-2 text-sm text-n-amber-11"
          data-testid="lgpd-anonymize-open"
        >
          {{ t('LGPD.ANONYMIZE.OPEN_CONVERSATIONS', openConversations) }}
        </div>
        <div class="flex flex-col gap-2">
          <p class="m-0 text-sm font-medium text-n-slate-12">
            {{ t('LGPD.ANONYMIZE.WHAT_CHANGES') }}
          </p>
          <ul
            class="m-0 flex list-disc flex-col gap-1 ps-4 text-sm text-n-slate-11"
          >
            <li>{{ t('LGPD.ANONYMIZE.CHANGE_PROFILE') }}</li>
            <li>{{ t('LGPD.ANONYMIZE.CHANGE_TEXT') }}</li>
            <li>{{ t('LGPD.ANONYMIZE.CHANGE_FILES') }}</li>
            <li>{{ t('LGPD.ANONYMIZE.CHANGE_SCHEDULED') }}</li>
            <li>{{ t('LGPD.ANONYMIZE.CHANGE_KEPT') }}</li>
          </ul>
          <ul
            v-if="previewItems.length"
            class="m-0 flex flex-wrap gap-2 p-0"
            data-testid="lgpd-anonymize-preview"
          >
            <li
              v-for="item in previewItems"
              :key="item.key"
              class="list-none rounded-md bg-n-alpha-2 px-2 py-1 text-xs text-n-slate-12"
            >
              {{ item.text }}
            </li>
          </ul>
          <p class="m-0 text-xs text-n-slate-11">
            {{ t('LGPD.ANONYMIZE.OUTSIDE') }}
          </p>
        </div>
        <TextArea
          v-model="reason"
          data-testid="lgpd-anonymize-reason"
          :label="t('LGPD.ANONYMIZE.REASON_LABEL')"
          :placeholder="t('LGPD.ANONYMIZE.REASON_PLACEHOLDER')"
          :max-length="MAX_REASON"
        />
        <div class="flex min-w-0 flex-col gap-1">
          <Input
            v-model="confirmation"
            data-testid="lgpd-anonymize-confirmation"
            autocomplete="off"
            :label="t('LGPD.ANONYMIZE.CONFIRM_LABEL', { name: contactName })"
            :placeholder="contactName"
          />
        </div>
      </template>
      <p
        v-if="error"
        role="alert"
        class="m-0 text-sm text-n-ruby-11"
        data-testid="lgpd-anonymize-error"
      >
        {{ error }}
      </p>
    </div>
  </Dialog>
</template>
