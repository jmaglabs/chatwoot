<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import MessageDetailsAPI from 'dashboard/api/messageDetails';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import MessageDetailsSection from './details/MessageDetailsSection.vue';
import MessageDetailsRow from './details/MessageDetailsRow.vue';
import MessageDetailsAd from './details/MessageDetailsAd.vue';

// "Ver detalhes da mensagem": current status (with the platform's error when
// it failed), the ad behind the message (when it came from one), channel,
// author, the dates the server knows and the technical ids, in sections that
// open and close. A step the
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

// The ad section is open by default; with it, the technical ids start closed.
const hasAd = computed(() => !!details.value?.ad);
const adSectionTitle = computed(() =>
  details.value?.ad?.kind === 'post'
    ? t('MESSAGE_DETAILS.SECTIONS.POST')
    : t('MESSAGE_DETAILS.SECTIONS.AD')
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
    :description="t('MESSAGE_DETAILS.SUBTITLE')"
    :cancel-button-label="t('MESSAGE_DETAILS.CLOSE')"
    :show-confirm-button="false"
    width="xl"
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
      class="flex flex-col min-w-0 gap-3"
      data-test-id="message-details"
    >
      <div class="flex flex-col min-w-0 gap-2">
        <div class="flex flex-wrap items-center min-w-0 gap-x-3 gap-y-1.5">
          <span
            class="inline-flex items-center gap-1.5 px-2 py-1 text-sm font-medium rounded-md"
            :class="statusStyle.class"
            data-test-id="message-details-status"
          >
            <Icon :icon="statusStyle.icon" class="flex-shrink-0 size-4" />
            {{ statusLabel }}
          </span>
          <span
            class="min-w-0 text-sm break-words text-n-slate-11"
            data-test-id="message-details-summary"
          >
            {{ channelLabel }}
            <template v-if="details.channel?.inbox_name">
              · {{ details.channel.inbox_name }}
            </template>
          </span>
        </div>
        <div
          v-if="details.external_error"
          class="flex flex-col gap-1 p-2.5 text-sm rounded-lg bg-n-ruby-2 text-n-ruby-11"
          data-test-id="message-details-error"
        >
          <span class="text-xs font-medium">
            {{ t('MESSAGE_DETAILS.FAILURE_REASON') }}
          </span>
          <span class="break-words">{{ details.external_error }}</span>
        </div>
      </div>

      <MessageDetailsSection
        v-if="hasAd"
        :title="adSectionTitle"
        icon="i-lucide-megaphone"
        test-id="message-details-ad-section"
      >
        <MessageDetailsAd :ad="details.ad" />
      </MessageDetailsSection>

      <MessageDetailsSection
        :title="t('MESSAGE_DETAILS.SECTIONS.ORIGIN')"
        icon="i-lucide-inbox"
        test-id="message-details-origin-section"
      >
        <dl class="flex flex-col gap-2.5 m-0">
          <MessageDetailsRow
            :label="t('MESSAGE_DETAILS.FIELDS.CHANNEL')"
            :value="channelLabel"
          />
          <MessageDetailsRow
            :label="t('MESSAGE_DETAILS.FIELDS.INBOX')"
            :value="details.channel?.inbox_name"
          />
          <MessageDetailsRow
            :label="t('MESSAGE_DETAILS.FIELDS.AUTHOR')"
            :value="authorLabel"
            test-id="message-details-author"
          />
          <MessageDetailsRow
            v-if="viaLabel"
            :label="t('MESSAGE_DETAILS.FIELDS.VIA')"
            :value="viaLabel"
          />
        </dl>
      </MessageDetailsSection>

      <MessageDetailsSection
        :title="t('MESSAGE_DETAILS.SECTIONS.TIMELINE')"
        icon="i-lucide-calendar-clock"
        test-id="message-details-timeline-section"
      >
        <ol
          class="flex flex-col gap-0 p-0 m-0 list-none"
          data-test-id="message-details-timeline"
        >
          <li
            v-for="step in timeline"
            :key="step.key"
            class="flex items-center gap-3 py-2 border-b border-n-weak last:border-b-0 first:pt-0 last:pb-0"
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
      </MessageDetailsSection>

      <MessageDetailsSection
        v-if="Array.isArray(details.read_by)"
        :title="t('MESSAGE_DETAILS.SECTIONS.READ_BY')"
        icon="i-lucide-user-check"
        test-id="message-details-read-by"
      >
        <template v-if="readBy.length" #badge>
          <span
            class="px-1.5 text-xs font-medium rounded-md tabular-nums bg-n-alpha-2 text-n-slate-11"
          >
            {{ readBy.length }}
          </span>
        </template>
        <p class="m-0 text-xs text-n-slate-10">
          {{ t('MESSAGE_DETAILS.READ_BY_HINT') }}
        </p>
        <ul v-if="readBy.length" class="flex flex-col gap-0 p-0 m-0 list-none">
          <li
            v-for="reader in readBy"
            :key="reader.id"
            class="flex items-center gap-3 py-2 border-b border-n-weak last:border-b-0 last:pb-0"
          >
            <Icon
              icon="i-lucide-user"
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
      </MessageDetailsSection>

      <MessageDetailsSection
        :title="t('MESSAGE_DETAILS.SECTIONS.IDS')"
        icon="i-lucide-fingerprint"
        :default-open="!hasAd"
        test-id="message-details-ids-section"
      >
        <dl class="flex flex-col gap-2.5 m-0">
          <MessageDetailsRow
            :label="t('MESSAGE_DETAILS.FIELDS.CHATWOOT_ID')"
            :value="details.id"
            copy
            test-id="message-details-id"
            copy-test-id="copy-chatwoot-id"
          />
          <MessageDetailsRow
            v-if="details.source_id"
            :label="t('MESSAGE_DETAILS.FIELDS.PLATFORM_ID')"
            :value="details.source_id"
            :hint="platformIdHint"
            copy
            test-id="message-details-source-id"
            copy-test-id="copy-source-id"
          />
        </dl>
      </MessageDetailsSection>
    </div>
  </Dialog>
</template>
