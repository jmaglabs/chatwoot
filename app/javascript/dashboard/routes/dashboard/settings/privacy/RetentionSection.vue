<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import LgpdAPI from 'dashboard/api/lgpd';
import { formatDateTime } from './formatDate';

import Input from 'dashboard/components-next/input/Input.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';

// Automatic retention: off by default. Before turning it on (or changing the
// months while on), the administrator sees how many contacts would be
// anonymized. The count is read-only: nothing runs from this page.
const PREVIEW_DELAY = 400;

const { t, locale } = useI18n();

const isLoading = ref(true);
const loadFailed = ref(false);
const settings = ref(null);
const months = ref('');
const preview = ref(null);
const isPreviewing = ref(false);
const isSaving = ref(false);
const confirmDialog = ref(null);
let previewTimer = null;

const enabled = computed(() => !!settings.value?.enabled);
const monthsNumber = computed(() => Number.parseInt(months.value, 10));
const monthsValid = computed(
  () =>
    Number.isInteger(monthsNumber.value) &&
    monthsNumber.value >= (settings.value?.min_months || 6) &&
    monthsNumber.value <= (settings.value?.max_months || 120)
);
const monthsChanged = computed(
  () => monthsValid.value && monthsNumber.value !== settings.value?.months
);
const previewCount = computed(
  () => preview.value?.eligible_count ?? settings.value?.eligible_count ?? 0
);
const lastRun = computed(() => {
  const run = settings.value?.last_run;
  if (!run) return '';
  return t('LGPD.RETENTION.LAST_RUN', {
    date: formatDateTime(run.started_at, locale.value),
    count: run.items_processed || 0,
  });
});

const apply = data => {
  settings.value = data;
  months.value = String(data.months);
  preview.value = null;
};

const load = async () => {
  isLoading.value = true;
  loadFailed.value = false;
  try {
    const { data } = await LgpdAPI.getRetention();
    apply(data);
  } catch (_) {
    loadFailed.value = true;
  } finally {
    isLoading.value = false;
  }
};

const loadPreview = async () => {
  if (!monthsValid.value) return;
  isPreviewing.value = true;
  try {
    const { data } = await LgpdAPI.getRetention(monthsNumber.value);
    preview.value = data;
  } catch (_) {
    preview.value = null;
  } finally {
    isPreviewing.value = false;
  }
};

watch(months, () => {
  clearTimeout(previewTimer);
  if (!monthsChanged.value) {
    preview.value = null;
    return;
  }
  previewTimer = setTimeout(loadPreview, PREVIEW_DELAY);
});

const save = async changes => {
  if (isSaving.value) return;
  isSaving.value = true;
  try {
    const { data } = await LgpdAPI.updateRetention(changes);
    apply(data);
    confirmDialog.value?.close();
    useAlert(t('LGPD.RETENTION.SAVED'));
  } catch (_) {
    useAlert(t('LGPD.RETENTION.SAVE_ERROR'));
  } finally {
    isSaving.value = false;
  }
};

// The switch never turns itself on: it opens the confirmation first.
const onToggle = value => {
  if (!value) {
    save({ enabled: false });
    return;
  }
  if (!monthsValid.value) return;
  loadPreview();
  confirmDialog.value?.open();
};

const openSaveMonths = () => {
  loadPreview();
  confirmDialog.value?.open();
};

const confirm = () => save({ enabled: true, months: monthsNumber.value });

onMounted(load);
</script>

<template>
  <section
    class="flex flex-col gap-4 rounded-xl p-4 outline outline-1 -outline-offset-1 outline-n-weak"
    data-testid="lgpd-retention"
  >
    <div class="flex min-w-0 items-start justify-between gap-3">
      <div class="flex min-w-0 flex-col gap-1">
        <h3 class="mb-0 text-heading-2 text-n-slate-12">
          {{ t('LGPD.RETENTION.TITLE') }}
        </h3>
        <p class="mb-0 text-body-main text-n-slate-11">
          {{ t('LGPD.RETENTION.DESCRIPTION') }}
        </p>
      </div>
      <Switch
        v-if="settings"
        :model-value="enabled"
        data-testid="lgpd-retention-switch"
        :aria-label="t('LGPD.RETENTION.SWITCH_LABEL')"
        :disabled="isSaving"
        @update:model-value="onToggle"
      />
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
        data-testid="lgpd-retention-status"
      >
        {{
          enabled
            ? t('LGPD.RETENTION.ON', { months: settings.months })
            : t('LGPD.RETENTION.OFF')
        }}
      </p>
      <div class="flex flex-wrap items-end gap-3">
        <div class="w-40 max-w-full">
          <Input
            v-model="months"
            type="number"
            data-testid="lgpd-retention-months"
            :label="t('LGPD.RETENTION.MONTHS_LABEL')"
            :min="String(settings.min_months)"
            :max="String(settings.max_months)"
            :message-type="monthsValid ? 'info' : 'error'"
            :message="
              monthsValid
                ? ''
                : t('LGPD.RETENTION.MONTHS_ERROR', {
                    min: settings.min_months,
                    max: settings.max_months,
                  })
            "
          />
        </div>
        <NextButton
          v-if="enabled && monthsChanged"
          data-testid="lgpd-retention-save-months"
          :label="t('LGPD.RETENTION.SAVE_MONTHS')"
          slate
          faded
          sm
          :disabled="isSaving"
          @click="openSaveMonths"
        />
      </div>
      <p
        class="mb-0 text-body-main text-n-slate-11"
        data-testid="lgpd-retention-count"
      >
        <Spinner v-if="isPreviewing" class="inline-block" />
        {{
          t(
            'LGPD.RETENTION.ELIGIBLE',
            {
              count: previewCount,
              months: monthsValid ? monthsNumber : settings.months,
            },
            previewCount
          )
        }}
      </p>
      <ul
        class="m-0 flex list-disc flex-col gap-1 ps-4 text-label-small text-n-slate-11"
      >
        <li>{{ t('LGPD.RETENTION.RULE_SKIP') }}</li>
        <li>
          {{ t('LGPD.RETENTION.RULE_DAILY', { limit: settings.daily_limit }) }}
        </li>
        <li>{{ t('LGPD.RETENTION.RULE_BACKGROUND') }}</li>
      </ul>
      <p
        v-if="lastRun"
        class="mb-0 text-label-small text-n-slate-11"
        data-testid="lgpd-retention-last-run"
      >
        {{ lastRun }}
      </p>
    </template>
    <Dialog
      ref="confirmDialog"
      type="alert"
      :title="t('LGPD.RETENTION.CONFIRM_TITLE')"
      :description="
        t(
          'LGPD.RETENTION.CONFIRM_DESCRIPTION',
          { count: previewCount, months: monthsNumber },
          previewCount
        )
      "
      :confirm-button-label="t('LGPD.RETENTION.CONFIRM')"
      :is-loading="isSaving || isPreviewing"
      :disable-confirm-button="isSaving || isPreviewing || !monthsValid"
      @confirm="confirm"
    />
  </section>
</template>
