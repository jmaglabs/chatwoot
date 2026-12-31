<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { formatBytes } from 'shared/helpers/FileHelper';
import Button from 'dashboard/components-next/button/Button.vue';
import FileIcon from 'dashboard/components-next/icon/FileIcon.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import KnowledgeSubjectSelect from './KnowledgeSubjectSelect.vue';
import { aiErrorLabel } from '../../../settings/crmAi/helpers';

const props = defineProps({
  file: { type: Object, required: true },
  isBusy: { type: Boolean, default: false },
  // No AI ready: nothing new is separated.
  aiBlocked: { type: Boolean, default: false },
});

// organize: separate a new file; convert: a ready one, after asking; review:
// check its topics; discard: give the topics up and keep the file.
const emit = defineEmits([
  'toggle',
  'view',
  'download',
  'remove',
  'subject',
  'organize',
  'convert',
  'review',
  'discard',
]);

const { t, locale } = useI18n();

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
  review: 'bg-n-amber-3 text-n-amber-11',
  ready: 'bg-n-teal-3 text-n-teal-11',
  failed: 'bg-n-ruby-3 text-n-ruby-11',
};

const isReady = computed(() => props.file.status === 'ready');
const isFailed = computed(() => props.file.status === 'failed');
// Read, and not used by any agent until its topics are confirmed.
const isWaiting = computed(() => props.file.status === 'review');
const topics = computed(() => props.file.topics?.status);
const isSeparating = computed(() => topics.value === 'working');
const details = computed(() => {
  const [size, unit] = formatBytes(props.file.byte_size, 1).split(' ');
  const localSize = Number(size).toLocaleString(locale.value.replace('_', '-'));
  return `${props.file.kind.toUpperCase()} · ${localSize} ${unit}`;
});
const statusLabel = computed(
  () =>
    ({
      reading: t('CRM_KNOWLEDGE.FILES.READING'),
      review: t('CRM_KNOWLEDGE.TOPICS.WAITING'),
      ready: t('CRM_KNOWLEDGE.FILES.READY'),
      failed: t('CRM_KNOWLEDGE.FILES.FAILED'),
    })[props.file.status]
);
const progress = computed(() => {
  const { done, total } = props.file.topics || {};
  return total ? Math.floor((done * 100) / total) : 0;
});
// Why the separation stopped: of this work, of the account or of the AI.
const failureCause = code => {
  const own = {
    unreadable: () => t('CRM_KNOWLEDGE.TOPICS.INCOMPLETE'),
    incomplete: () => t('CRM_KNOWLEDGE.TOPICS.INCOMPLETE'),
    empty: () => t('CRM_KNOWLEDGE.TOPICS.EMPTY'),
    internal: () => t('CRM_KNOWLEDGE.TOPICS.INTERNAL'),
    disabled: () => t('CRM_KNOWLEDGE.TOPICS.BLOCKED'),
    provider_missing: () => t('CRM_KNOWLEDGE.TOPICS.BLOCKED'),
    over_budget: () => t('CRM_KNOWLEDGE.TOPICS.BLOCKED'),
  };
  return own[code]?.() || aiErrorLabel(t, code);
};
const topicsNote = computed(() => {
  if (isSeparating.value) {
    return t('CRM_KNOWLEDGE.TOPICS.WORKING', { percent: progress.value });
  }
  if (topics.value === 'ready') {
    const { count } = props.file.topics;
    return t('CRM_KNOWLEDGE.TOPICS.READY', { count }, count);
  }
  if (topics.value === 'failed') {
    const cause = failureCause(props.file.topics.failure);
    return t('CRM_KNOWLEDGE.TOPICS.FAILED', { cause });
  }
  return isWaiting.value ? t('CRM_KNOWLEDGE.TOPICS.NONE') : '';
});
const note = computed(() => {
  if (isFailed.value) {
    const key = FAILURES[props.file.failure] || 'INTERNAL';
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    return t(`CRM_KNOWLEDGE.FILES.FAILURES.${key}`);
  }
  // Also before confirming, while the original can still be checked.
  if ((isReady.value || isWaiting.value) && props.file.image_pages > 0) {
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
            v-if="!file.active && !isWaiting"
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
        <p
          v-if="topicsNote"
          class="flex items-start gap-1.5 mb-0 text-xs break-words"
          :class="topics === 'failed' ? 'text-n-ruby-11' : 'text-n-slate-11'"
          role="status"
          data-testid="knowledge-file-topics"
        >
          <Spinner v-if="isSeparating" :size="12" class="mt-0.5 shrink-0" />
          <span class="min-w-0">{{ topicsNote }}</span>
        </p>
      </div>
      <Switch
        v-if="!isFailed && !isWaiting"
        :model-value="file.active"
        class="mt-1"
        :disabled="isBusy"
        :aria-label="t('CRM_KNOWLEDGE.FILES.ACTIVE', { name: file.name })"
        :title="t('CRM_KNOWLEDGE.FILES.ACTIVE', { name: file.name })"
        data-testid="knowledge-file-active"
        @update:model-value="value => emit('toggle', value)"
      />
    </div>
    <div
      v-if="isReady || isWaiting"
      class="flex flex-wrap items-center gap-2 empty:hidden"
    >
      <Button
        v-if="topics === 'ready'"
        data-testid="knowledge-file-review"
        :label="t('CRM_KNOWLEDGE.TOPICS.REVIEW')"
        icon="i-lucide-list-checks"
        size="xs"
        type="button"
        @click="emit('review')"
      />
      <Button
        v-if="topics === 'failed' || (isWaiting && !topics)"
        data-testid="knowledge-file-organize"
        :label="
          topics ? t('CRM_KNOWLEDGE.RETRY') : t('CRM_KNOWLEDGE.TOPICS.ORGANIZE')
        "
        icon="i-lucide-sparkles"
        size="xs"
        type="button"
        :disabled="isBusy || aiBlocked"
        @click="emit('organize')"
      />
      <Button
        v-if="isReady && !topics"
        data-testid="knowledge-file-convert"
        :label="t('CRM_KNOWLEDGE.TOPICS.CONVERT')"
        icon="i-lucide-sparkles"
        variant="faded"
        size="xs"
        type="button"
        :disabled="isBusy || aiBlocked"
        @click="emit('convert')"
      />
      <Button
        v-if="topics"
        data-testid="knowledge-file-discard"
        :label="
          isSeparating
            ? t('CRM_KNOWLEDGE.CANCEL')
            : t('CRM_KNOWLEDGE.TOPICS.DISCARD')
        "
        variant="faded"
        color="slate"
        size="xs"
        type="button"
        :disabled="isBusy"
        @click="emit('discard')"
      />
    </div>
    <div class="flex flex-wrap items-center gap-2">
      <KnowledgeSubjectSelect
        :subject="file.subject"
        :name="file.name"
        :disabled="isBusy"
        @change="value => emit('subject', value)"
      />
      <Button
        v-if="isReady || isWaiting"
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
        :disabled="isBusy"
        @click="emit('remove')"
      />
    </div>
  </li>
</template>
