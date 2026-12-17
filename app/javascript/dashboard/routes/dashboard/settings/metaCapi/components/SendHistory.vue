<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import MetaCapiAPI from 'dashboard/api/metaCapi';
import Select from 'dashboard/components-next/select/Select.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';

// "Send history" of the Meta page: each conversion event of the account, what
// happened to it and why, with "Try again" for the ones that can still go.
const props = defineProps({
  events: { type: Array, default: () => [] },
});

const STATUSES = ['pending', 'sending', 'sent', 'failed', 'skipped', 'expired'];
const STATUS_CLASSES = {
  sent: 'bg-n-teal-3 text-n-teal-11',
  failed: 'bg-n-ruby-3 text-n-ruby-11',
  expired: 'bg-n-ruby-3 text-n-ruby-11',
  skipped: 'bg-n-slate-3 text-n-slate-11',
  pending: 'bg-n-amber-3 text-n-amber-11',
  sending: 'bg-n-amber-3 text-n-amber-11',
};

const { t, locale } = useI18n();

const rows = ref([]);
const meta = ref({ total: 0, page: 1, per_page: 25 });
const status = ref('');
const metaEvent = ref('');
const page = ref(1);
const isLoading = ref(true);
const loadFailed = ref(false);
const resending = ref(null);
const rowErrors = ref({});

const statusOptions = computed(() => [
  { value: '', label: t('META_CAPI.HISTORY.ALL_STATUSES') },
  ...STATUSES.map(value => ({
    value,
    label: t(`META_CAPI.HISTORY.STATUSES.${value}`),
  })),
]);
const eventOptions = computed(() => [
  { value: '', label: t('META_CAPI.HISTORY.ALL_EVENTS') },
  ...props.events.map(name => ({ value: name, label: name })),
]);
const pages = computed(() =>
  Math.max(1, Math.ceil(meta.value.total / (meta.value.per_page || 25)))
);

const dateFormatter = computed(
  () =>
    new Intl.DateTimeFormat(String(locale.value || 'en').replace('_', '-'), {
      dateStyle: 'short',
      timeStyle: 'short',
    })
);
const formatDate = value => {
  if (!value) return '';
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? '' : dateFormatter.value.format(date);
};
const formatValue = row => {
  if (row.value === null || row.value === undefined) return '';
  try {
    return new Intl.NumberFormat(
      String(locale.value || 'en').replace('_', '-'),
      {
        style: 'currency',
        currency: row.currency || 'BRL',
      }
    ).format(row.value);
  } catch (_) {
    return String(row.value);
  }
};

// The reason shown under the event: the skip reason, or Meta's answer.
const reasonFor = row => {
  if (row.status === 'skipped' && row.skip_reason) {
    return t(`META_CAPI.HISTORY.SKIP_REASONS.${row.skip_reason}`);
  }
  if (row.status === 'expired') return t('META_CAPI.HISTORY.EXPIRED_HELP');
  return row.error_message || '';
};

const load = async () => {
  isLoading.value = true;
  loadFailed.value = false;
  try {
    const params = { page: page.value };
    if (status.value) params.status = status.value;
    if (metaEvent.value) params.meta_event = metaEvent.value;
    const { data } = await MetaCapiAPI.getEvents(params);
    rows.value = data.payload || [];
    meta.value = data.meta || meta.value;
  } catch (_) {
    loadFailed.value = true;
  } finally {
    isLoading.value = false;
  }
};

const goTo = value => {
  page.value = Math.min(Math.max(1, value), pages.value);
  load();
};

const resend = async row => {
  if (resending.value) return;
  resending.value = row.id;
  rowErrors.value = { ...rowErrors.value, [row.id]: '' };
  try {
    const { data } = await MetaCapiAPI.resendEvent(row.id);
    rows.value = rows.value.map(item => (item.id === row.id ? data : item));
    useAlert(t('META_CAPI.HISTORY.RESENT'));
  } catch (error) {
    rowErrors.value = {
      ...rowErrors.value,
      [row.id]:
        error?.response?.data?.message || t('META_CAPI.HISTORY.RESEND_ERROR'),
    };
  } finally {
    resending.value = null;
  }
};

watch([status, metaEvent], () => {
  page.value = 1;
  load();
});

onMounted(load);
</script>

<template>
  <section
    class="flex flex-col gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4"
    data-testid="meta-history"
  >
    <div class="flex flex-wrap items-start justify-between gap-2">
      <div class="flex flex-col gap-1 min-w-0">
        <h3 class="text-heading-2 text-n-slate-12 mb-0">
          {{ t('META_CAPI.HISTORY.TITLE') }}
        </h3>
        <p class="text-body-main text-n-slate-11 mb-0">
          {{ t('META_CAPI.HISTORY.DESCRIPTION') }}
        </p>
      </div>
      <NextButton
        data-testid="meta-history-refresh"
        :label="t('META_CAPI.HISTORY.REFRESH')"
        icon="i-lucide-refresh-cw"
        slate
        faded
        sm
        :disabled="isLoading"
        @click="load"
      />
    </div>

    <div class="flex flex-wrap gap-2">
      <Select
        v-model="status"
        data-testid="meta-history-status"
        :options="statusOptions"
        :aria-label="t('META_CAPI.HISTORY.STATUS_FILTER')"
      />
      <Select
        v-model="metaEvent"
        data-testid="meta-history-event"
        :options="eventOptions"
        :aria-label="t('META_CAPI.HISTORY.EVENT_FILTER')"
      />
    </div>

    <div
      v-if="isLoading"
      class="flex items-center gap-2 text-n-slate-11 text-body-main"
      data-testid="meta-history-loading"
    >
      <Spinner />
      {{ t('META_CAPI.LOADING') }}
    </div>

    <div
      v-else-if="loadFailed"
      role="alert"
      class="flex flex-wrap items-center justify-between gap-3 rounded-xl bg-n-ruby-3 text-n-ruby-11 px-4 py-3 text-body-main"
      data-testid="meta-history-error"
    >
      <span class="min-w-0 break-words">{{
        t('META_CAPI.HISTORY.LOAD_ERROR')
      }}</span>
      <NextButton :label="t('META_CAPI.RETRY')" slate faded sm @click="load" />
    </div>

    <p
      v-else-if="!rows.length"
      class="text-body-main text-n-slate-11 mb-0"
      data-testid="meta-history-empty"
    >
      {{ t('META_CAPI.HISTORY.EMPTY') }}
    </p>

    <template v-else>
      <ul class="flex flex-col gap-2 m-0 p-0 list-none">
        <li
          v-for="row in rows"
          :key="row.id"
          class="flex flex-col gap-1 rounded-lg bg-n-alpha-1 p-3 min-w-0"
          :data-testid="`meta-history-row-${row.id}`"
        >
          <div class="flex flex-wrap items-center gap-2">
            <span class="text-heading-3 text-n-slate-12 break-words min-w-0">
              {{ row.meta_event }}
            </span>
            <span
              class="rounded-md px-2 py-0.5 text-label-small"
              :class="STATUS_CLASSES[row.status] || STATUS_CLASSES.skipped"
              :data-testid="`meta-history-status-${row.id}`"
            >
              {{ t(`META_CAPI.HISTORY.STATUSES.${row.status}`) }}
            </span>
            <span
              v-if="row.test"
              class="rounded-md px-2 py-0.5 text-label-small bg-n-amber-3 text-n-amber-11"
            >
              {{ t('META_CAPI.HISTORY.TEST') }}
            </span>
          </div>
          <span class="text-label-small text-n-slate-11 break-words">
            {{
              t('META_CAPI.HISTORY.WHEN', { date: formatDate(row.event_time) })
            }}
            <template v-if="row.contact?.name">
              · {{ row.contact.name }}
            </template>
            <template v-if="row.ad?.headline">
              · {{ t('META_CAPI.HISTORY.AD', { name: row.ad.headline }) }}
            </template>
            <template v-if="formatValue(row)">
              · {{ formatValue(row) }}
            </template>
          </span>
          <span
            v-if="reasonFor(row)"
            class="text-body-main break-words"
            :class="
              ['failed', 'expired'].includes(row.status)
                ? 'text-n-ruby-11'
                : 'text-n-slate-11'
            "
            :data-testid="`meta-history-reason-${row.id}`"
          >
            {{ reasonFor(row) }}
          </span>
          <span
            v-if="row.http_status || row.attempts > 1"
            class="text-label-small text-n-slate-11 break-words"
          >
            <template v-if="row.http_status">
              {{ t('META_CAPI.HISTORY.HTTP', { code: row.http_status }) }}
            </template>
            <template v-if="row.attempts > 1">
              · {{ t('META_CAPI.HISTORY.ATTEMPTS', { count: row.attempts }) }}
            </template>
          </span>
          <div v-if="row.can_retry">
            <NextButton
              :data-testid="`meta-history-resend-${row.id}`"
              :label="t('META_CAPI.HISTORY.RESEND')"
              icon="i-lucide-rotate-cw"
              slate
              faded
              xs
              :is-loading="resending === row.id"
              :disabled="!!resending"
              @click="resend(row)"
            />
          </div>
          <p
            v-if="rowErrors[row.id]"
            role="alert"
            class="text-body-main text-n-ruby-11 mb-0 break-words"
          >
            {{ rowErrors[row.id] }}
          </p>
        </li>
      </ul>

      <div
        v-if="pages > 1"
        class="flex flex-wrap items-center justify-between gap-2 text-body-main text-n-slate-11"
        data-testid="meta-history-pages"
      >
        <NextButton
          data-testid="meta-history-prev"
          :label="t('META_CAPI.HISTORY.NEWER')"
          slate
          ghost
          sm
          :disabled="page <= 1"
          @click="goTo(page - 1)"
        />
        <span>{{ t('META_CAPI.HISTORY.PAGE', { page, pages }) }}</span>
        <NextButton
          data-testid="meta-history-next"
          :label="t('META_CAPI.HISTORY.OLDER')"
          slate
          ghost
          sm
          :disabled="page >= pages"
          @click="goTo(page + 1)"
        />
      </div>
    </template>
  </section>
</template>
