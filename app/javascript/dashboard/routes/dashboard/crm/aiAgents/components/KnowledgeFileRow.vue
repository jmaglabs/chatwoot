<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { formatBytes } from 'shared/helpers/FileHelper';
import Button from 'dashboard/components-next/button/Button.vue';
import FileIcon from 'dashboard/components-next/icon/FileIcon.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';

const props = defineProps({
  file: { type: Object, required: true },
  isBusy: { type: Boolean, default: false },
});

const emit = defineEmits(['toggle', 'view', 'download', 'remove']);

const { t, locale } = useI18n();

const isConfirming = ref(false);

const FAILURES = {
  empty: 'EMPTY',
  scanned: 'SCANNED',
  garbled: 'GARBLED',
  password: 'PASSWORD',
  wrong_type: 'WRONG_TYPE',
  damaged: 'DAMAGED',
  too_heavy: 'TOO_HEAVY',
  too_many_pages: 'TOO_MANY_PAGES',
  too_long: 'TOO_LONG',
  too_slow: 'TOO_SLOW',
};

const STATUS_CLASSES = {
  reading: 'bg-n-alpha-2 text-n-slate-11',
  ready: 'bg-n-teal-3 text-n-teal-11',
  failed: 'bg-n-ruby-3 text-n-ruby-11',
};

const isReady = computed(() => props.file.status === 'ready');
const isFailed = computed(() => props.file.status === 'failed');
const details = computed(() => {
  const [size, unit] = formatBytes(props.file.byte_size, 1).split(' ');
  const localSize = Number(size).toLocaleString(locale.value.replace('_', '-'));
  return `${props.file.kind.toUpperCase()} · ${localSize} ${unit}`;
});
const statusLabel = computed(
  () =>
    ({
      reading: t('CRM_KNOWLEDGE.FILES.READING'),
      ready: t('CRM_KNOWLEDGE.FILES.READY'),
      failed: t('CRM_KNOWLEDGE.FILES.FAILED'),
    })[props.file.status]
);
const note = computed(() => {
  if (isFailed.value) {
    const key = FAILURES[props.file.failure] || 'INTERNAL';
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    return t(`CRM_KNOWLEDGE.FILES.FAILURES.${key}`);
  }
  if (isReady.value && props.file.image_pages > 0) {
    return t('CRM_KNOWLEDGE.FILES.IMAGE_PAGES', {
      count: props.file.image_pages,
      total: props.file.pages,
    });
  }
  return '';
});
</script>

<template>
  <li data-testid="knowledge-file-row" class="flex flex-col gap-2 px-4 py-3">
    <div class="flex items-start gap-3">
      <span
        class="grid flex-shrink-0 rounded-lg size-9 place-content-center bg-n-alpha-2 text-n-slate-11"
      >
        <FileIcon :file-type="file.kind" class="size-5" />
      </span>
      <div class="flex flex-col flex-1 min-w-0 gap-1">
        <span
          class="text-sm font-medium break-words"
          :class="file.active ? 'text-n-slate-12' : 'text-n-slate-10'"
        >
          {{ file.name }}
        </span>
        <div class="flex flex-wrap items-center gap-2 text-xs text-n-slate-11">
          <span>{{ details }}</span>
          <span
            class="inline-flex items-center gap-1 px-2 py-0.5 rounded-full"
            :class="STATUS_CLASSES[file.status]"
            data-testid="knowledge-file-status"
          >
            <Spinner v-if="file.status === 'reading'" :size="12" />
            {{ statusLabel }}
          </span>
          <span
            v-if="!file.active"
            class="px-2 py-0.5 rounded-full bg-n-alpha-2"
          >
            {{ t('CRM_KNOWLEDGE.OFF') }}
          </span>
        </div>
        <p
          v-if="note"
          class="mb-0 text-xs break-words"
          :class="isFailed ? 'text-n-ruby-11' : 'text-n-slate-11'"
          data-testid="knowledge-file-note"
        >
          {{ note }}
        </p>
      </div>
      <Switch
        v-if="!isFailed"
        :model-value="file.active"
        class="mt-1"
        :disabled="isBusy"
        :aria-label="t('CRM_KNOWLEDGE.FILES.ACTIVE', { name: file.name })"
        :title="t('CRM_KNOWLEDGE.FILES.ACTIVE', { name: file.name })"
        data-testid="knowledge-file-active"
        @update:model-value="value => emit('toggle', value)"
      />
    </div>
    <div class="flex flex-wrap items-center gap-2">
      <template v-if="isConfirming">
        <span class="text-xs text-n-ruby-11">
          {{ t('CRM_KNOWLEDGE.FILES.CONFIRM_DELETE') }}
        </span>
        <Button
          data-testid="knowledge-file-confirm-delete"
          :label="t('CRM_KNOWLEDGE.DELETE')"
          color="ruby"
          size="xs"
          type="button"
          :is-loading="isBusy"
          @click="emit('remove')"
        />
        <Button
          :label="t('CRM_KNOWLEDGE.CANCEL')"
          variant="faded"
          color="slate"
          size="xs"
          type="button"
          @click="isConfirming = false"
        />
      </template>
      <template v-else>
        <Button
          v-if="isReady"
          data-testid="knowledge-file-view"
          :label="t('CRM_KNOWLEDGE.FILES.VIEW')"
          icon="i-lucide-eye"
          variant="ghost"
          color="slate"
          size="xs"
          type="button"
          @click="emit('view')"
        />
        <Button
          data-testid="knowledge-file-download"
          :label="t('CRM_KNOWLEDGE.FILES.DOWNLOAD')"
          icon="i-lucide-download"
          variant="ghost"
          color="slate"
          size="xs"
          type="button"
          @click="emit('download')"
        />
        <Button
          data-testid="knowledge-file-delete"
          :label="t('CRM_KNOWLEDGE.DELETE')"
          icon="i-lucide-trash-2"
          variant="ghost"
          color="slate"
          size="xs"
          type="button"
          @click="isConfirming = true"
        />
      </template>
    </div>
  </li>
</template>
