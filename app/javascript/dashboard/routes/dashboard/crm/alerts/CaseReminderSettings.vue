<script setup>
// Admin control of Atendimento: how the team is reminded of a
// support case that nobody answered (every N hours, at most X times).
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';

// Beside the type filter there is no room for its name on a phone: only the bell
// shows there (the name stays for screen readers and as a tip).
defineProps({ iconOnPhone: { type: Boolean, default: false } });

const DEFAULTS = { enabled: true, interval: 24, max: 3 };
const INTERVAL_RANGE = [1, 168];
const MAX_RANGE = [1, 10];

const { t } = useI18n();
const { currentAccount, updateAccount } = useAccount();

const dialogRef = ref(null);
const enabled = ref(DEFAULTS.enabled);
const interval = ref(DEFAULTS.interval);
const max = ref(DEFAULTS.max);
const isSaving = ref(false);

const inRange = (value, [min, top]) => {
  const number = Number(value);
  return Number.isInteger(number) && number >= min && number <= top;
};

const pick = (value, range, fallback) =>
  inRange(value, range) ? Number(value) : fallback;

const intervalValid = computed(() => inRange(interval.value, INTERVAL_RANGE));
const maxValid = computed(() => inRange(max.value, MAX_RANGE));

const open = () => {
  const settings = currentAccount.value?.settings || {};
  enabled.value = settings.case_reminder_enabled !== false;
  interval.value = pick(
    settings.case_reminder_interval_hours,
    INTERVAL_RANGE,
    DEFAULTS.interval
  );
  max.value = pick(settings.case_reminder_max, MAX_RANGE, DEFAULTS.max);
  dialogRef.value?.open();
};

const save = async () => {
  if (!intervalValid.value || !maxValid.value) return;
  isSaving.value = true;
  try {
    await updateAccount(
      {
        case_reminder_enabled: enabled.value,
        case_reminder_interval_hours: Number(interval.value),
        case_reminder_max: Number(max.value),
      },
      { silent: true }
    );
    useAlert(t('CRM_ALERTS.CASE_REMINDERS.SAVED'));
    dialogRef.value?.close();
  } catch {
    useAlert(t('CRM_ALERTS.CASE_REMINDERS.ERROR'));
  } finally {
    isSaving.value = false;
  }
};
</script>

<template>
  <Button
    data-testid="crm-case-reminders"
    :label="t('CRM_ALERTS.CASE_REMINDERS.BUTTON')"
    icon="i-lucide-bell-ring"
    variant="faded"
    color="slate"
    size="sm"
    type="button"
    :title="t('CRM_ALERTS.CASE_REMINDERS.BUTTON')"
    :class="{ 'max-sm:[&>span.truncate]:sr-only': iconOnPhone }"
    @click="open"
  />
  <Dialog
    ref="dialogRef"
    :title="t('CRM_ALERTS.CASE_REMINDERS.TITLE')"
    :description="t('CRM_ALERTS.CASE_REMINDERS.DESCRIPTION')"
    :confirm-button-label="t('CRM_ALERTS.CASE_REMINDERS.SAVE')"
    :is-loading="isSaving"
    :disable-confirm-button="isSaving || !intervalValid || !maxValid"
    @confirm="save"
  >
    <div class="flex flex-col gap-4 min-w-0">
      <label class="flex items-start gap-3 mb-0 min-w-0 cursor-pointer">
        <Switch
          v-model="enabled"
          class="mt-0.5 shrink-0"
          data-testid="crm-case-reminders-enabled"
          :aria-label="t('CRM_ALERTS.CASE_REMINDERS.ENABLED')"
        />
        <span class="min-w-0 text-sm break-words text-n-slate-12">
          {{ t('CRM_ALERTS.CASE_REMINDERS.ENABLED') }}
        </span>
      </label>
      <Input
        v-model="interval"
        data-testid="crm-case-reminders-interval"
        type="number"
        :min="String(INTERVAL_RANGE[0])"
        :max="String(INTERVAL_RANGE[1])"
        :disabled="!enabled"
        :label="t('CRM_ALERTS.CASE_REMINDERS.INTERVAL')"
        :message="
          intervalValid ? '' : t('CRM_ALERTS.CASE_REMINDERS.INTERVAL_ERROR')
        "
        :message-type="intervalValid ? 'info' : 'error'"
      />
      <Input
        v-model="max"
        data-testid="crm-case-reminders-max"
        type="number"
        :min="String(MAX_RANGE[0])"
        :max="String(MAX_RANGE[1])"
        :disabled="!enabled"
        :label="t('CRM_ALERTS.CASE_REMINDERS.MAX')"
        :message="maxValid ? '' : t('CRM_ALERTS.CASE_REMINDERS.MAX_ERROR')"
        :message-type="maxValid ? 'info' : 'error'"
      />
      <p class="mb-0 text-sm break-words text-n-slate-11">
        {{ t('CRM_ALERTS.CASE_REMINDERS.HINT') }}
      </p>
    </div>
  </Dialog>
</template>
