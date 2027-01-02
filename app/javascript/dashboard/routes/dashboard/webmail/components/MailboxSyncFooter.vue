<script setup>
import { computed, onBeforeUnmount, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import {
  formatSyncAgo,
  formatSyncTime,
  syncNextAttempt,
  syncReasonKey,
  syncedAccounts,
} from '../helpers/syncStatus';

const props = defineProps({
  // Accounts shown by the list: the selected one, or all in "Todas as contas".
  accounts: { type: Array, default: () => [] },
  // "Todas as contas" with more than one account: each line names its account.
  showAccount: { type: Boolean, default: false },
  isLoading: { type: Boolean, default: false },
});

const emit = defineEmits(['refresh']);

// "há X min" keeps moving between API answers.
const TICK_MS = 30 * 1000;

const { t, locale } = useI18n();
const now = ref(new Date());
let timer = null;

onMounted(() => {
  timer = setInterval(() => {
    now.value = new Date();
  }, TICK_MS);
});

onBeforeUnmount(() => clearInterval(timer));

const keyFor = (base, showAccount) => (showAccount ? `${base}_FOR` : base);

// Since when it fails, why and what to do, and when the next attempt is.
const failureOf = (sync, accountName, options) => {
  const failure = t(keyFor('WEBMAIL.SYNC.FAILED', props.showAccount), {
    account: accountName,
    since: formatSyncTime(sync.failing_since || sync.last_error_at, options),
    reason: t(syncReasonKey(sync.error)),
  });
  const nextAttempt = syncNextAttempt(sync, options.now);
  if (!nextAttempt) return failure;
  const time = formatSyncTime(nextAttempt, options);
  return `${failure} ${t('WEBMAIL.SYNC.NEXT_ATTEMPT', { time })}`;
};

const lines = computed(() =>
  syncedAccounts(props.accounts).map(account => {
    const { last_success_at: lastSuccessAt } = account.sync;
    const accountName = account.email || account.name;
    const options = { locale: locale.value, now: now.value };
    const status = lastSuccessAt
      ? t(keyFor('WEBMAIL.SYNC.LAST', props.showAccount), {
          account: accountName,
          ago: formatSyncAgo(lastSuccessAt, {
            ...options,
            justNow: t('WEBMAIL.SYNC.JUST_NOW'),
          }),
          time: formatSyncTime(lastSuccessAt, options),
        })
      : t(keyFor('WEBMAIL.SYNC.NEVER', props.showAccount), {
          account: accountName,
        });
    const failure = account.sync.error
      ? failureOf(account.sync, accountName, options)
      : '';
    return { id: account.id, status, failure };
  })
);

const hasFailure = computed(() => lines.value.some(line => line.failure));
</script>

<template>
  <footer
    class="flex flex-shrink-0 items-start gap-2 border-t border-n-weak px-4 py-2 text-xs"
    :aria-label="t('WEBMAIL.SYNC.TITLE')"
    data-test="sync-footer"
  >
    <ul class="flex min-w-0 flex-1 flex-col gap-1">
      <li
        v-for="line in lines"
        :key="line.id"
        class="flex flex-col gap-0.5"
        :data-test="`sync-line-${line.id}`"
      >
        <span class="text-n-slate-11" data-test="sync-status">
          {{ line.status }}
        </span>
        <span
          v-if="line.failure"
          class="flex items-start gap-1 text-n-ruby-11"
          data-test="sync-failure"
        >
          <span
            class="i-lucide-circle-alert mt-px size-3.5 flex-shrink-0"
            aria-hidden="true"
          />
          <span class="min-w-0 break-words">{{ line.failure }}</span>
        </span>
      </li>
    </ul>
    <Button
      v-if="hasFailure"
      type="button"
      icon="i-lucide-refresh-cw"
      variant="ghost"
      color="slate"
      size="xs"
      :aria-label="t('WEBMAIL.SYNC.REFRESH')"
      :title="t('WEBMAIL.SYNC.REFRESH')"
      :disabled="isLoading"
      data-test="sync-refresh"
      @click="emit('refresh')"
    />
  </footer>
</template>
