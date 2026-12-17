<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { toIntlLocale } from './intlLocale';
import NextButton from 'dashboard/components-next/button/Button.vue';
import ExternalLookupResult from './ExternalLookupResult.vue';

const props = defineProps({
  // idle | loading | found | not_found | error | no_data
  status: { type: String, default: 'idle' },
  result: { type: Object, default: null },
  errorCode: { type: String, default: '' },
  systemName: { type: String, default: '' },
  isPending: { type: Boolean, default: false },
});

const emit = defineEmits(['refresh']);
const { t, locale } = useI18n();

const AGENT_ERRORS = ['timeout', 'unauthorized', 'connection'];

const system = computed(
  () => props.systemName || t('EXTERNAL_CONTACT_LOOKUP.PANEL.SECTION_FALLBACK')
);

const errorReason = computed(() => {
  if (!props.errorCode || props.errorCode === 'request_failed') return '';
  const key = AGENT_ERRORS.includes(props.errorCode)
    ? props.errorCode
    : 'default';
  return t(`EXTERNAL_CONTACT_LOOKUP.PANEL.AGENT_ERRORS.${key}`);
});

const lookedUpAt = computed(() => {
  const value = props.result?.looked_up_at;
  if (!value) return '';
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return '';
  return date.toLocaleTimeString(toIntlLocale(locale.value), {
    hour: '2-digit',
    minute: '2-digit',
  });
});

const showRefresh = computed(() =>
  ['found', 'not_found', 'no_data'].includes(props.status)
);
</script>

<template>
  <div
    class="flex flex-col gap-3 p-3 min-w-0"
    :aria-busy="isPending ? 'true' : 'false'"
    data-testid="external-lookup-section"
  >
    <p
      v-if="status === 'loading'"
      class="flex items-center gap-2 m-0 text-sm text-n-slate-11"
      role="status"
    >
      <span
        class="i-lucide-loader-circle size-4 animate-spin flex-shrink-0"
        aria-hidden="true"
      />
      <span class="min-w-0 break-words">
        {{ t('EXTERNAL_CONTACT_LOOKUP.PANEL.LOADING', { system }) }}
      </span>
    </p>

    <ExternalLookupResult
      v-else-if="status === 'found' && result?.data"
      :data="result.data"
    />

    <p
      v-else-if="status === 'not_found'"
      class="m-0 text-sm text-n-slate-11 break-words"
    >
      {{ t('EXTERNAL_CONTACT_LOOKUP.PANEL.NOT_FOUND', { system }) }}
    </p>

    <p
      v-else-if="status === 'no_data'"
      class="m-0 text-sm text-n-slate-11 break-words"
    >
      {{ t('EXTERNAL_CONTACT_LOOKUP.PANEL.NO_DATA') }}
    </p>

    <div
      v-else-if="status === 'error'"
      class="flex flex-col gap-1 min-w-0"
      role="alert"
    >
      <p class="m-0 text-sm text-n-amber-11 break-words">
        {{ t('EXTERNAL_CONTACT_LOOKUP.PANEL.ERROR', { system }) }}
        <template v-if="errorReason">{{ errorReason }}</template>
      </p>
      <p class="m-0 text-xs text-n-slate-11 break-words">
        {{ t('EXTERNAL_CONTACT_LOOKUP.PANEL.ERROR_HINT') }}
      </p>
    </div>

    <div
      v-if="status !== 'loading' && status !== 'idle'"
      class="flex flex-wrap items-center justify-between gap-x-3 gap-y-1"
    >
      <span
        v-if="lookedUpAt && status !== 'error'"
        class="text-xs text-n-slate-10 min-w-0"
        data-testid="external-lookup-time"
      >
        {{
          t('EXTERNAL_CONTACT_LOOKUP.PANEL.LOOKED_UP_AT', { time: lookedUpAt })
        }}
        <template v-if="result?.cached">
          · {{ t('EXTERNAL_CONTACT_LOOKUP.PANEL.CACHED') }}
        </template>
      </span>
      <NextButton
        v-if="showRefresh"
        :label="t('EXTERNAL_CONTACT_LOOKUP.PANEL.REFRESH')"
        icon="i-lucide-refresh-cw"
        slate
        link
        xs
        :disabled="isPending"
        data-testid="external-lookup-refresh"
        @click="emit('refresh')"
      />
      <NextButton
        v-else-if="status === 'error'"
        :label="t('EXTERNAL_CONTACT_LOOKUP.PANEL.RETRY')"
        icon="i-lucide-rotate-cw"
        slate
        faded
        xs
        :disabled="isPending"
        data-testid="external-lookup-retry"
        @click="emit('refresh')"
      />
    </div>
  </div>
</template>
