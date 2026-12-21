<script setup>
import { onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import LgpdAPI from 'dashboard/api/lgpd';
import { formatDateTime } from './formatDate';

import NextButton from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';

// Anonymized contacts: only the ID, who, when, why and how many records.
const { t, locale } = useI18n();

const isLoading = ref(true);
const loadFailed = ref(false);
const items = ref([]);
const doneCount = ref(0);

const load = async () => {
  isLoading.value = true;
  loadFailed.value = false;
  try {
    const { data } = await LgpdAPI.getAnonymizations();
    items.value = data.payload || [];
    doneCount.value = data.done_count || 0;
  } catch (_) {
    loadFailed.value = true;
  } finally {
    isLoading.value = false;
  }
};

const statusTone = status =>
  ({
    done: 'text-n-teal-11',
    failed: 'text-n-ruby-11',
  })[status] || 'text-n-amber-11';

const who = item =>
  item.source === 'retention'
    ? t('LGPD.ANONYMIZATIONS.BY_RETENTION')
    : item.requested_by?.name || t('LGPD.ANONYMIZATIONS.BY_UNKNOWN');

onMounted(load);
</script>

<template>
  <section
    class="flex flex-col gap-4 rounded-xl p-4 outline outline-1 -outline-offset-1 outline-n-weak"
    data-testid="lgpd-anonymizations"
  >
    <div class="flex min-w-0 flex-col gap-1">
      <h3 class="mb-0 text-heading-2 text-n-slate-12">
        {{ t('LGPD.ANONYMIZATIONS.TITLE') }}
      </h3>
      <p class="mb-0 text-body-main text-n-slate-11">
        {{ t('LGPD.ANONYMIZATIONS.DESCRIPTION') }}
      </p>
    </div>
    <div
      v-if="isLoading"
      class="flex items-center gap-2 text-body-main text-n-slate-11"
    >
      <Spinner />
      {{ t('LGPD.LOADING') }}
    </div>
    <div
      v-else-if="loadFailed"
      role="alert"
      class="flex flex-wrap items-center justify-between gap-3 rounded-xl bg-n-ruby-3 px-4 py-3 text-body-main text-n-ruby-11"
    >
      <span>{{ t('LGPD.LOAD_ERROR') }}</span>
      <NextButton :label="t('LGPD.RETRY')" slate faded sm @click="load" />
    </div>
    <template v-else>
      <p
        class="mb-0 text-body-main text-n-slate-12"
        data-testid="lgpd-anonymizations-count"
      >
        {{ t('LGPD.ANONYMIZATIONS.COUNT', doneCount) }}
      </p>
      <ul v-if="items.length" class="m-0 flex flex-col gap-2 p-0">
        <li
          v-for="item in items"
          :key="item.id"
          class="flex list-none flex-col gap-0.5 rounded-lg bg-n-alpha-1 px-3 py-2"
          data-testid="lgpd-anonymization-row"
        >
          <span class="flex flex-wrap gap-x-2 text-sm text-n-slate-12">
            <span class="font-medium">
              {{ t('LGPD.ANONYMIZATIONS.CONTACT', { id: item.contact_id }) }}
            </span>
            <span :class="statusTone(item.status)">
              {{
                t(`LGPD.ANONYMIZATIONS.STATUSES.${item.status.toUpperCase()}`)
              }}
            </span>
          </span>
          <span class="break-words text-xs text-n-slate-11">
            {{
              t('LGPD.ANONYMIZATIONS.WHO_WHEN', {
                who: who(item),
                date: formatDateTime(
                  item.finished_at || item.created_at,
                  locale
                ),
              })
            }}
          </span>
          <span v-if="item.reason" class="break-words text-xs text-n-slate-11">
            {{ t('LGPD.ANONYMIZATIONS.REASON', { reason: item.reason }) }}
          </span>
        </li>
      </ul>
      <p v-else class="mb-0 text-body-main text-n-slate-11">
        {{ t('LGPD.ANONYMIZATIONS.EMPTY') }}
      </p>
    </template>
  </section>
</template>
