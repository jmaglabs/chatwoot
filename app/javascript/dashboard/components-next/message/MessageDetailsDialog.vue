<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import MessageDetailsAPI from 'dashboard/api/messageDetails';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';

// "Ver detalhes da mensagem": current status (with the platform's error when
// it failed), ids, channel, author and the dates the server knows. A step the
// message went through without a saved time shows "Not recorded"; steps that
// did not happen are not listed. "Read by teammates" lists the first time each
// agent of the account opened the conversation after the message.
const props = defineProps({
  conversationId: {
    type: [String, Number],
    required: true,
  },
  messageId: {
    type: [String, Number],
    required: true,
  },
});

const emit = defineEmits(['close']);

const { t, locale } = useI18n();

const dialogRef = ref(null);
const details = ref(null);
const isLoading = ref(false);
const loadError = ref('');

const STATUS_STYLES = {
  sending: { icon: 'i-lucide-clock', class: 'bg-n-amber-3 text-n-amber-11' },
  sent: { icon: 'i-lucide-check', class: 'bg-n-slate-3 text-n-slate-12' },
  delivered: {
    icon: 'i-lucide-check-check',
    class: 'bg-n-slate-3 text-n-slate-12',
  },
  read: { icon: 'i-lucide-check-check', class: 'bg-n-teal-3 text-n-teal-11' },
  failed: {
    icon: 'i-lucide-circle-alert',
    class: 'bg-n-ruby-3 text-n-ruby-11',
  },
  received: {
    icon: 'i-lucide-arrow-down-left',
    class: 'bg-n-blue-3 text-n-blue-11',
  },
  note: { icon: 'i-lucide-lock', class: 'bg-n-amber-3 text-n-amber-11' },
};

const TIMELINE_ICONS = {
  created: 'i-lucide-message-square',
  received: 'i-lucide-arrow-down-left',
  sent_to_platform: 'i-lucide-send',
  delivered: 'i-lucide-check-check',
  read: 'i-lucide-eye',
  failed: 'i-lucide-circle-alert',
  edited: 'i-lucide-pencil',
  deleted: 'i-lucide-trash-2',
};

const upper = value => String(value || '').toUpperCase();

const formatDateTime = seconds => {
  if (!seconds) return '';
  const date = new Date(seconds * 1000);
  if (Number.isNaN(date.getTime())) return '';
  return new Intl.DateTimeFormat(locale.value.replace('_', '-'), {
    dateStyle: 'short',
    timeStyle: 'medium',
  }).format(date);
};

const statusStyle = computed(
  () => STATUS_STYLES[details.value?.status] || STATUS_STYLES.sent
);

const statusLabel = computed(() =>
  t(`MESSAGE_DETAILS.STATUS.${upper(details.value?.status)}`)
);

// Channel names and id hints of the WhatsApp providers linked by QR code.
const WHATSAPP_QR_KEYS = {
  evolution: 'EVOLUTION',
  uazapi: 'UAZAPI',
  zapi: 'ZAPI',
};

const channelKey = computed(() => {
  const { type, provider } = details.value?.channel || {};
  const byType = {
    'Channel::Email': 'EMAIL',
    'Channel::WebWidget': 'WEB_WIDGET',
    'Channel::Api': 'API',
    'Channel::FacebookPage': 'FACEBOOK',
    'Channel::Instagram': 'INSTAGRAM',
    'Channel::Telegram': 'TELEGRAM',
    'Channel::Line': 'LINE',
    'Channel::Sms': 'SMS',
    'Channel::TwilioSms': 'SMS',
    'Channel::TwilioVoice': 'TWILIO_VOICE',
    'Channel::Tiktok': 'TIKTOK',
    'Channel::TwitterProfile': 'TWITTER',
  };
  if (type === 'Channel::Whatsapp') {
    if (provider === 'whatsapp_cloud') return 'WHATSAPP_CLOUD';
    if (provider === 'waha') return 'WAHA';
    if (WHATSAPP_QR_KEYS[provider]) return WHATSAPP_QR_KEYS[provider];
    return 'WHATSAPP';
  }
  return byType[type] || null;
});

const channelLabel = computed(() => {
  if (channelKey.value)
    return t(`MESSAGE_DETAILS.CHANNELS.${channelKey.value}`);
  return String(details.value?.channel?.type || '').replace('Channel::', '');
});

const platformIdHint = computed(() => {
  const key = [
    'WHATSAPP_CLOUD',
    'WAHA',
    ...Object.values(WHATSAPP_QR_KEYS),
    'EMAIL',
  ].includes(channelKey.value)
    ? channelKey.value
    : 'DEFAULT';
  return t(`MESSAGE_DETAILS.PLATFORM_ID_HINT.${key}`);
});

const authorKind = computed(() =>
  t(`MESSAGE_DETAILS.AUTHORS.${upper(details.value?.author?.kind || 'system')}`)
);

const authorLabel = computed(() => {
  const name = details.value?.author?.name;
  return name ? `${authorKind.value} · ${name}` : authorKind.value;
});

const viaLabel = computed(() => {
  const via = details.value?.author?.via;
  if (!via) return '';
  const key = `MESSAGE_DETAILS.VIA.${upper(via)}`;
  const label = t(key);
  return label === key ? via : label;
});

const timeline = computed(() =>
  (details.value?.timeline || []).map(step => ({
    ...step,
    icon: TIMELINE_ICONS[step.key] || 'i-lucide-circle',
    label: t(`MESSAGE_DETAILS.TIMELINE.${upper(step.key)}`),
    value: step.at
      ? formatDateTime(step.at)
      : t('MESSAGE_DETAILS.NOT_RECORDED'),
  }))
);

const readBy = computed(() =>
  (details.value?.read_by || []).map(reader => ({
    ...reader,
    value: formatDateTime(reader.at),
  }))
);

async function load() {
  isLoading.value = true;
  loadError.value = '';
  try {
    const { data } = await MessageDetailsAPI.get(
      props.conversationId,
      props.messageId
    );
    details.value = data;
  } catch {
    loadError.value = t('MESSAGE_DETAILS.LOAD_ERROR');
  } finally {
    isLoading.value = false;
  }
}

async function copy(value) {
  try {
    await copyTextToClipboard(String(value));
    useAlert(t('MESSAGE_DETAILS.COPIED'));
  } catch {
    // The value stays visible in the dialog.
  }
}

function open() {
  details.value = null;
  dialogRef.value?.open();
  load();
}

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialogRef"
    :title="t('MESSAGE_DETAILS.TITLE')"
    :cancel-button-label="t('MESSAGE_DETAILS.CLOSE')"
    :show-confirm-button="false"
    width="lg"
    overflow-y-auto
    @close="emit('close')"
  >
    <p v-if="isLoading" class="m-0 text-sm text-n-slate-11">
      {{ t('MESSAGE_DETAILS.LOADING') }}
    </p>
    <p v-else-if="loadError" role="alert" class="m-0 text-sm text-n-ruby-11">
      {{ loadError }}
    </p>
    <div
      v-else-if="details"
      class="flex flex-col min-w-0 gap-4"
      data-test-id="message-details"
    >
      <section class="flex flex-col gap-2">
        <h4 class="m-0 text-xs font-medium uppercase text-n-slate-11">
          {{ t('MESSAGE_DETAILS.SECTIONS.STATUS') }}
        </h4>
        <span
          class="inline-flex items-center self-start gap-1.5 px-2 py-1 text-sm font-medium rounded-md"
          :class="statusStyle.class"
          data-test-id="message-details-status"
        >
          <Icon :icon="statusStyle.icon" class="flex-shrink-0 size-4" />
          {{ statusLabel }}
        </span>
        <div
          v-if="details.external_error"
          class="flex flex-col gap-1 p-2 text-sm rounded-md bg-n-ruby-2 text-n-ruby-11"
          data-test-id="message-details-error"
        >
          <span class="text-xs font-medium">
            {{ t('MESSAGE_DETAILS.FAILURE_REASON') }}
          </span>
          <span class="break-words">{{ details.external_error }}</span>
        </div>
      </section>

      <section class="flex flex-col gap-2">
        <h4 class="m-0 text-xs font-medium uppercase text-n-slate-11">
          {{ t('MESSAGE_DETAILS.SECTIONS.IDS') }}
        </h4>
        <dl class="flex flex-col gap-2 m-0">
          <div class="flex items-start justify-between min-w-0 gap-2">
            <div class="flex flex-col min-w-0">
              <dt class="text-xs text-n-slate-11">
                {{ t('MESSAGE_DETAILS.FIELDS.CHATWOOT_ID') }}
              </dt>
              <dd class="m-0 text-sm [overflow-wrap:anywhere] text-n-slate-12">
                <code data-test-id="message-details-id">{{ details.id }}</code>
              </dd>
            </div>
            <Button
              v-tooltip="t('MESSAGE_DETAILS.COPY')"
              :aria-label="t('MESSAGE_DETAILS.COPY')"
              xs
              ghost
              slate
              type="button"
              icon="i-lucide-copy"
              class="flex-shrink-0"
              data-test-id="copy-chatwoot-id"
              @click="copy(details.id)"
            />
          </div>
          <div
            v-if="details.source_id"
            class="flex items-start justify-between min-w-0 gap-2"
          >
            <div class="flex flex-col min-w-0">
              <dt class="text-xs text-n-slate-11">
                {{ t('MESSAGE_DETAILS.FIELDS.PLATFORM_ID') }}
              </dt>
              <dd class="m-0 text-sm [overflow-wrap:anywhere] text-n-slate-12">
                <code data-test-id="message-details-source-id">
                  {{ details.source_id }}
                </code>
              </dd>
              <dd class="m-0 text-xs text-n-slate-10">
                {{ platformIdHint }}
              </dd>
            </div>
            <Button
              v-tooltip="t('MESSAGE_DETAILS.COPY')"
              :aria-label="t('MESSAGE_DETAILS.COPY')"
              xs
              ghost
              slate
              type="button"
              icon="i-lucide-copy"
              class="flex-shrink-0"
              data-test-id="copy-source-id"
              @click="copy(details.source_id)"
            />
          </div>
        </dl>
      </section>

      <section class="flex flex-col gap-2">
        <h4 class="m-0 text-xs font-medium uppercase text-n-slate-11">
          {{ t('MESSAGE_DETAILS.SECTIONS.ORIGIN') }}
        </h4>
        <dl class="grid grid-cols-1 gap-2 m-0 sm:grid-cols-2">
          <div class="flex flex-col min-w-0">
            <dt class="text-xs text-n-slate-11">
              {{ t('MESSAGE_DETAILS.FIELDS.CHANNEL') }}
            </dt>
            <dd class="m-0 text-sm break-words text-n-slate-12">
              {{ channelLabel }}
            </dd>
          </div>
          <div class="flex flex-col min-w-0">
            <dt class="text-xs text-n-slate-11">
              {{ t('MESSAGE_DETAILS.FIELDS.INBOX') }}
            </dt>
            <dd class="m-0 text-sm break-words text-n-slate-12">
              {{ details.channel?.inbox_name }}
            </dd>
          </div>
          <div class="flex flex-col min-w-0">
            <dt class="text-xs text-n-slate-11">
              {{ t('MESSAGE_DETAILS.FIELDS.AUTHOR') }}
            </dt>
            <dd
              class="m-0 text-sm break-words text-n-slate-12"
              data-test-id="message-details-author"
            >
              {{ authorLabel }}
            </dd>
          </div>
          <div v-if="viaLabel" class="flex flex-col min-w-0">
            <dt class="text-xs text-n-slate-11">
              {{ t('MESSAGE_DETAILS.FIELDS.VIA') }}
            </dt>
            <dd class="m-0 text-sm break-words text-n-slate-12">
              {{ viaLabel }}
            </dd>
          </div>
        </dl>
      </section>

      <section class="flex flex-col gap-2">
        <h4 class="m-0 text-xs font-medium uppercase text-n-slate-11">
          {{ t('MESSAGE_DETAILS.SECTIONS.TIMELINE') }}
        </h4>
        <ol
          class="flex flex-col gap-0 p-0 m-0 list-none border rounded-lg border-n-weak"
          data-test-id="message-details-timeline"
        >
          <li
            v-for="step in timeline"
            :key="step.key"
            class="flex items-center gap-3 px-3 py-2 border-b border-n-weak last:border-b-0"
          >
            <Icon
              :icon="step.icon"
              class="flex-shrink-0 size-4 text-n-slate-11"
            />
            <div
              class="flex flex-wrap items-baseline justify-between flex-1 min-w-0 gap-x-3"
            >
              <span class="text-sm text-n-slate-12">{{ step.label }}</span>
              <span
                class="text-sm tabular-nums"
                :class="step.at ? 'text-n-slate-12' : 'text-n-slate-10 italic'"
              >
                {{ step.value }}
              </span>
            </div>
          </li>
        </ol>
      </section>

      <section
        v-if="Array.isArray(details.read_by)"
        class="flex flex-col gap-2"
        data-test-id="message-details-read-by"
      >
        <h4 class="m-0 text-xs font-medium uppercase text-n-slate-11">
          {{ t('MESSAGE_DETAILS.SECTIONS.READ_BY') }}
        </h4>
        <p class="m-0 text-xs text-n-slate-10">
          {{ t('MESSAGE_DETAILS.READ_BY_HINT') }}
        </p>
        <ul
          v-if="readBy.length"
          class="flex flex-col gap-0 p-0 m-0 list-none border rounded-lg border-n-weak"
        >
          <li
            v-for="reader in readBy"
            :key="reader.id"
            class="flex items-center gap-3 px-3 py-2 border-b border-n-weak last:border-b-0"
          >
            <Icon
              icon="i-lucide-user-check"
              class="flex-shrink-0 size-4 text-n-slate-11"
            />
            <div
              class="flex flex-wrap items-baseline justify-between flex-1 min-w-0 gap-x-3"
            >
              <span class="min-w-0 text-sm break-words text-n-slate-12">
                {{ reader.name }}
              </span>
              <span class="text-sm tabular-nums text-n-slate-12">
                {{ reader.value }}
              </span>
            </div>
          </li>
        </ul>
        <p v-else class="m-0 text-sm italic text-n-slate-10">
          {{ t('MESSAGE_DETAILS.NOT_RECORDED') }}
        </p>
      </section>
    </div>
  </Dialog>
</template>
