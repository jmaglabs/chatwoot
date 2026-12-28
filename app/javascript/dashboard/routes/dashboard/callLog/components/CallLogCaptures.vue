<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';

import Button from 'dashboard/components-next/button/Button.vue';
import { useCallRecordingDownload } from 'dashboard/composables/useCallRecordingDownload';

// What there is to hear and read of a call of the list, or why there is nothing. The
// player and the text open under the row, where they have room.
const props = defineProps({
  call: { type: Object, required: true },
  isOpen: { type: Boolean, default: false },
});

// 'recording', 'transcript', or '' to close.
const emit = defineEmits(['open']);

const { t } = useI18n();
const { canDownload, isDownloading, downloadRecording } =
  useCallRecordingDownload();

const READY = 'ready';
const REASON_COLORS = { pending: 'text-n-amber-11', failed: 'text-n-ruby-11' };

const reasonOf = (kind, state) => ({
  key: `${kind}_${state}`.toUpperCase(),
  color: REASON_COLORS[state] || 'text-n-slate-11',
});

// One sentence when both are missing for the same reason.
const reasons = computed(() => {
  const { source, recording, transcript } = props.call;
  if (source === 'video') return [reasonOf('both', 'video')];
  if (recording === transcript) {
    return recording === READY ? [] : [reasonOf('both', recording)];
  }
  return Object.entries({ recording, transcript })
    .filter(([, state]) => state !== READY)
    .map(([kind, state]) => reasonOf(kind, state));
});

const callName = computed(() =>
  t('WHATSAPP_VOICE_CALL.CAPTURES.NUMBERED_CALL', {
    number: props.call.display_id,
  })
);
const hasDownload = computed(
  () => canDownload.value && props.call.recording === READY
);
const download = () =>
  downloadRecording({
    callId: props.call.call_id,
    number: props.call.display_id,
    createdAt: props.call.created_at,
    source: props.call.source,
    parts: props.call.recording_parts,
  });

const actions = computed(() => {
  const ready = [
    ['recording', 'PLAY', 'OPEN_RECORDING', 'i-lucide-play'],
    ['transcript', 'SHOW_TRANSCRIPT', 'OPEN_TRANSCRIPT', 'i-lucide-file-text'],
  ].filter(([kind]) => props.call[kind] === READY);
  if (props.isOpen && ready.length) {
    return [
      { kind: '', label: t('CALL_LOG.CAPTURES.CLOSE'), icon: 'i-lucide-x' },
    ];
  }
  return ready.map(([kind, key, name, icon]) => ({
    kind,
    icon,
    label: t(`WHATSAPP_VOICE_CALL.CAPTURES.${key}`),
    name: t(`WHATSAPP_VOICE_CALL.CAPTURES.${name}`, {
      call: callName.value,
    }),
  }));
});
</script>

<template>
  <div class="flex flex-col gap-1" data-keep-row>
    <div v-if="actions.length" class="flex flex-wrap items-center gap-1.5">
      <Button
        v-for="action in actions"
        :key="action.kind"
        type="button"
        xs
        faded
        slate
        :icon="action.icon"
        :label="action.label"
        :aria-label="action.name"
        :aria-expanded="isOpen"
        :data-testid="`call-log-open-${action.kind || 'nothing'}`"
        @click="emit('open', action.kind)"
      />
      <Button
        v-if="hasDownload"
        type="button"
        xs
        faded
        slate
        icon="i-lucide-download"
        :label="t('WHATSAPP_VOICE_CALL.CAPTURES.DOWNLOAD')"
        :aria-label="
          t('WHATSAPP_VOICE_CALL.CAPTURES.DOWNLOAD_NAMED', { call: callName })
        "
        :is-loading="isDownloading"
        data-testid="call-log-download"
        @click="download"
      />
    </div>
    <p
      v-for="reason in reasons"
      :key="reason.key"
      class="m-0 text-xs break-words"
      :class="reason.color"
    >
      {{ t(`CALL_LOG.CAPTURES.${reason.key}`) }}
    </p>
  </div>
</template>
