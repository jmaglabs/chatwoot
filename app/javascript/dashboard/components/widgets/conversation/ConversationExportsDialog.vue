<script setup>
import { computed, onUnmounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import ConversationExportsAPI from 'dashboard/api/conversationExports';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Button from 'dashboard/components-next/button/Button.vue';

// "Ver exportações": the PDF exports of this conversation (administrators see
// all, agents their own), who asked, with which options, its SHA-256 and an
// "Open PDF" button while the file is within its 30 days.
const props = defineProps({
  conversationId: {
    type: [String, Number],
    required: true,
  },
});

const emit = defineEmits(['export']);

const POLL_INTERVAL_MS = 5000;
const OBJECT_URL_TTL_MS = 60000;
const IN_PROGRESS = ['pending', 'processing'];

const { t, locale } = useI18n();

const dialogRef = ref(null);
const exportsList = ref([]);
const isLoading = ref(false);
const loadError = ref('');
const downloadingId = ref(null);
let pollTimer = null;
let isOpen = false;

const hasInProgress = computed(() =>
  exportsList.value.some(item => IN_PROGRESS.includes(item.status))
);

const formatDateTime = value => {
  if (!value) return '';
  const date =
    typeof value === 'number' ? new Date(value * 1000) : new Date(value);
  if (Number.isNaN(date.getTime())) return '';
  return new Intl.DateTimeFormat(locale.value.replace('_', '-'), {
    dateStyle: 'short',
    timeStyle: 'short',
  }).format(date);
};

const formatSize = bytes => {
  if (!bytes) return '';
  if (bytes < 1024 * 1024) return `${Math.max(1, Math.round(bytes / 1024))} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
};

const periodLabel = item => {
  if (!item.since && !item.until) {
    return t('CONVERSATION_EXPORTS.HISTORY.WHOLE_CONVERSATION');
  }
  return t('CONVERSATION_EXPORTS.HISTORY.PERIOD', {
    since: item.since ? formatDateTime(item.since) : '…',
    until: item.until ? formatDateTime(item.until) : '…',
  });
};

const errorLabel = item =>
  item.error_message === 'too_many_messages'
    ? t('CONVERSATION_EXPORTS.HISTORY.ERRORS.TOO_MANY_MESSAGES')
    : t('CONVERSATION_EXPORTS.HISTORY.ERRORS.GENERATION_FAILED');

const statusLabel = status =>
  ({
    pending: t('CONVERSATION_EXPORTS.HISTORY.STATUS.PENDING'),
    processing: t('CONVERSATION_EXPORTS.HISTORY.STATUS.PROCESSING'),
    completed: t('CONVERSATION_EXPORTS.HISTORY.STATUS.COMPLETED'),
    failed: t('CONVERSATION_EXPORTS.HISTORY.STATUS.FAILED'),
    expired: t('CONVERSATION_EXPORTS.HISTORY.STATUS.EXPIRED'),
  })[status] || status;

const statusClass = status =>
  ({
    completed: 'bg-n-teal-3 text-n-teal-11',
    failed: 'bg-n-ruby-3 text-n-ruby-11',
    expired: 'bg-n-slate-3 text-n-slate-11',
  })[status] || 'bg-n-amber-3 text-n-amber-11';

const stopPolling = () => {
  if (pollTimer) clearTimeout(pollTimer);
  pollTimer = null;
};

async function load({ silent = false } = {}) {
  if (!silent) isLoading.value = true;
  loadError.value = '';
  try {
    const { data } = await ConversationExportsAPI.list(props.conversationId);
    exportsList.value = data.payload || [];
  } catch {
    if (!silent) loadError.value = t('CONVERSATION_EXPORTS.HISTORY.LOAD_ERROR');
  } finally {
    isLoading.value = false;
  }
  stopPolling();
  if (isOpen && hasInProgress.value) {
    pollTimer = setTimeout(() => load({ silent: true }), POLL_INTERVAL_MS);
  }
}

const onExportUpdated = data => {
  if (!isOpen) return;
  const shown = exportsList.value.some(item => item.id === data?.id);
  if (shown) load({ silent: true });
};

function open() {
  isOpen = true;
  exportsList.value = [];
  emitter.on(BUS_EVENTS.CONVERSATION_EXPORT_UPDATED, onExportUpdated);
  dialogRef.value?.open();
  load();
}

function onClose() {
  isOpen = false;
  stopPolling();
  emitter.off(BUS_EVENTS.CONVERSATION_EXPORT_UPDATED, onExportUpdated);
}

const showPdf = (blob, tab) => {
  const url = URL.createObjectURL(blob);
  if (tab && !tab.closed) {
    tab.location.href = url;
  } else {
    const link = document.createElement('a');
    link.href = url;
    link.target = '_blank';
    link.rel = 'noopener';
    link.click();
  }
  setTimeout(() => URL.revokeObjectURL(url), OBJECT_URL_TTL_MS);
};

async function download(item) {
  downloadingId.value = item.id;
  // Opened during the click so the browser does not block it as a pop-up.
  const tab = window.open('', '_blank');
  try {
    const { data } = await ConversationExportsAPI.download(
      props.conversationId,
      item.id
    );
    showPdf(new Blob([data], { type: 'application/pdf' }), tab);
  } catch (error) {
    tab?.close();
    if (error?.response?.status === 410) {
      useAlert(t('CONVERSATION_EXPORTS.HISTORY.EXPIRED'));
      load({ silent: true });
    } else {
      useAlert(t('CONVERSATION_EXPORTS.HISTORY.DOWNLOAD_ERROR'));
    }
  } finally {
    downloadingId.value = null;
  }
}

async function copyHash(hash) {
  try {
    await copyTextToClipboard(hash);
    useAlert(t('CONVERSATION_EXPORTS.HISTORY.HASH_COPIED'));
  } catch {
    // The hash stays visible in the dialog and in the PDF footer.
  }
}

function newExport() {
  dialogRef.value?.close();
  emit('export');
}

onUnmounted(onClose);

defineExpose({ open, reload: () => load({ silent: true }) });
</script>

<template>
  <Dialog
    ref="dialogRef"
    :title="t('CONVERSATION_EXPORTS.HISTORY.TITLE')"
    :description="t('CONVERSATION_EXPORTS.HISTORY.DESCRIPTION')"
    :cancel-button-label="t('CONVERSATION_EXPORTS.HISTORY.CLOSE')"
    :confirm-button-label="t('CONVERSATION_EXPORTS.HISTORY.NEW_EXPORT')"
    width="2xl"
    overflow-y-auto
    @confirm="newExport"
    @close="onClose"
  >
    <p v-if="isLoading" class="m-0 text-sm text-n-slate-11">
      {{ t('CONVERSATION_EXPORTS.HISTORY.LOADING') }}
    </p>
    <p v-else-if="loadError" role="alert" class="m-0 text-sm text-n-ruby-11">
      {{ loadError }}
    </p>
    <p v-else-if="!exportsList.length" class="m-0 text-sm text-n-slate-11">
      {{ t('CONVERSATION_EXPORTS.HISTORY.EMPTY') }}
    </p>
    <ul v-else class="flex flex-col gap-3 p-0 m-0 list-none">
      <li
        v-for="item in exportsList"
        :key="item.id"
        class="flex flex-col gap-2 p-3 border rounded-lg border-n-weak"
        data-test-id="conversation-export"
      >
        <div class="flex flex-wrap items-center justify-between gap-2">
          <div class="flex flex-col min-w-0">
            <span class="text-sm font-medium text-n-slate-12">
              {{
                t('CONVERSATION_EXPORTS.HISTORY.ITEM_TITLE', {
                  id: item.id,
                  date: formatDateTime(item.created_at),
                })
              }}
            </span>
            <span class="text-xs text-n-slate-11">
              {{
                t('CONVERSATION_EXPORTS.HISTORY.REQUESTED_BY', {
                  name:
                    item.user?.name ||
                    t('CONVERSATION_EXPORTS.HISTORY.UNKNOWN_USER'),
                })
              }}
            </span>
          </div>
          <div class="flex items-center gap-2">
            <span
              class="px-2 py-0.5 text-xs font-medium rounded-md"
              :class="statusClass(item.status)"
            >
              {{ statusLabel(item.status) }}
            </span>
            <Button
              v-if="item.downloadable"
              size="sm"
              icon="i-lucide-file-text"
              :label="t('CONVERSATION_EXPORTS.HISTORY.DOWNLOAD')"
              :is-loading="downloadingId === item.id"
              @click="download(item)"
            />
          </div>
        </div>

        <ul
          class="flex flex-col gap-1 p-0 m-0 text-xs list-none text-n-slate-11"
        >
          <li>{{ periodLabel(item) }}</li>
          <li>
            {{
              item.include_private
                ? t('CONVERSATION_EXPORTS.HISTORY.WITH_PRIVATE')
                : t('CONVERSATION_EXPORTS.HISTORY.WITHOUT_PRIVATE')
            }}
          </li>
          <li v-if="item.messages_count != null">
            {{
              t('CONVERSATION_EXPORTS.HISTORY.SUMMARY', {
                count: item.messages_count,
                size: formatSize(item.file_size),
              })
            }}
          </li>
          <li v-if="item.downloadable && item.expires_at">
            {{
              t('CONVERSATION_EXPORTS.HISTORY.AVAILABLE_UNTIL', {
                date: formatDateTime(item.expires_at),
              })
            }}
          </li>
          <li v-if="item.status === 'expired'">
            {{ t('CONVERSATION_EXPORTS.HISTORY.EXPIRED') }}
          </li>
          <li v-if="item.status === 'failed'" class="text-n-ruby-11">
            {{ errorLabel(item) }}
          </li>
          <li v-if="item.file_sha256" class="flex items-center gap-1 min-w-0">
            <span class="flex-shrink-0">
              {{ t('CONVERSATION_EXPORTS.HISTORY.FILE_HASH') }}
            </span>
            <code class="truncate">{{ item.file_sha256 }}</code>
            <Button
              v-tooltip="t('CONVERSATION_EXPORTS.HISTORY.COPY_HASH')"
              xs
              ghost
              slate
              icon="i-lucide-copy"
              @click="copyHash(item.file_sha256)"
            />
          </li>
        </ul>
      </li>
    </ul>
  </Dialog>
</template>
