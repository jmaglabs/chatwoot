<script setup>
// "Temperatura automática" of the leads (administrators, in Regras de leads):
// a message of the contact makes the lead hot; with no news it cools to warm
// after some days and to cold after some more (Crm::Leads::Temperature).
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';

const DEFAULTS = { enabled: true, hotDays: 3, warmDays: 7 };
const HOT_RANGE = [1, 90];
const WARM_RANGE = [1, 180];

const { t } = useI18n();
const { currentAccount, updateAccount } = useAccount();

const dialogRef = ref(null);
const enabled = ref(DEFAULTS.enabled);
const hotDays = ref(DEFAULTS.hotDays);
const warmDays = ref(DEFAULTS.warmDays);
const isSaving = ref(false);

const inRange = (value, [min, top]) => {
  const number = Number(value);
  return Number.isInteger(number) && number >= min && number <= top;
};

const pick = (value, range, fallback) =>
  inRange(value, range) ? Number(value) : fallback;

const hotValid = computed(() => inRange(hotDays.value, HOT_RANGE));
const warmValid = computed(() => inRange(warmDays.value, WARM_RANGE));

const open = () => {
  const settings = currentAccount?.value?.settings || {};
  enabled.value = settings.lead_temperature_auto !== false;
  hotDays.value = pick(
    settings.lead_temperature_hot_days,
    HOT_RANGE,
    DEFAULTS.hotDays
  );
  warmDays.value = pick(
    settings.lead_temperature_warm_days,
    WARM_RANGE,
    DEFAULTS.warmDays
  );
  dialogRef.value?.open();
};

const save = async () => {
  if (!hotValid.value || !warmValid.value) return;
  isSaving.value = true;
  try {
    await updateAccount(
      {
        lead_temperature_auto: enabled.value,
        lead_temperature_hot_days: Number(hotDays.value),
        lead_temperature_warm_days: Number(warmDays.value),
      },
      { silent: true }
    );
    useAlert(t('CRM_LEADS.AUTO_TEMPERATURE.SAVED'));
    dialogRef.value?.close();
  } catch {
    useAlert(t('CRM_LEADS.AUTO_TEMPERATURE.ERROR'));
  } finally {
    isSaving.value = false;
  }
};
</script>

<template>
  <Button
    data-testid="lead-temperature-settings"
    :label="t('CRM_LEADS.AUTO_TEMPERATURE.BUTTON')"
    icon="i-lucide-thermometer"
    variant="faded"
    color="slate"
    size="sm"
    type="button"
    @click="open"
  />
  <Dialog
    ref="dialogRef"
    :title="t('CRM_LEADS.AUTO_TEMPERATURE.TITLE')"
    :description="t('CRM_LEADS.AUTO_TEMPERATURE.DESCRIPTION')"
    :confirm-button-label="t('CRM_LEADS.AUTO_TEMPERATURE.SAVE')"
    :is-loading="isSaving"
    :disable-confirm-button="isSaving || !hotValid || !warmValid"
    @confirm="save"
  >
    <div class="flex flex-col gap-4 min-w-0">
      <label class="flex items-start gap-3 mb-0 min-w-0 cursor-pointer">
        <Switch
          v-model="enabled"
          class="mt-0.5 shrink-0"
          data-testid="lead-temperature-enabled"
          :aria-label="t('CRM_LEADS.AUTO_TEMPERATURE.ENABLED')"
        />
        <span class="min-w-0 text-sm break-words text-n-slate-12">
          {{ t('CRM_LEADS.AUTO_TEMPERATURE.ENABLED') }}
        </span>
      </label>
      <Input
        v-model="hotDays"
        data-testid="lead-temperature-hot-days"
        type="number"
        :min="String(HOT_RANGE[0])"
        :max="String(HOT_RANGE[1])"
        :disabled="!enabled"
        :label="t('CRM_LEADS.AUTO_TEMPERATURE.HOT_DAYS')"
        :message="hotValid ? '' : t('CRM_LEADS.AUTO_TEMPERATURE.HOT_ERROR')"
        :message-type="hotValid ? 'info' : 'error'"
      />
      <Input
        v-model="warmDays"
        data-testid="lead-temperature-warm-days"
        type="number"
        :min="String(WARM_RANGE[0])"
        :max="String(WARM_RANGE[1])"
        :disabled="!enabled"
        :label="t('CRM_LEADS.AUTO_TEMPERATURE.WARM_DAYS')"
        :message="warmValid ? '' : t('CRM_LEADS.AUTO_TEMPERATURE.WARM_ERROR')"
        :message-type="warmValid ? 'info' : 'error'"
      />
      <ul
        class="flex flex-col gap-1 mb-0 ps-4 text-sm list-disc break-words text-n-slate-11"
      >
        <li>{{ t('CRM_LEADS.AUTO_TEMPERATURE.HINT_HEAT') }}</li>
        <li>
          {{
            t('CRM_LEADS.AUTO_TEMPERATURE.HINT_COOL', {
              hot: hotValid ? Number(hotDays) : DEFAULTS.hotDays,
              warm: warmValid ? Number(warmDays) : DEFAULTS.warmDays,
            })
          }}
        </li>
        <li>{{ t('CRM_LEADS.AUTO_TEMPERATURE.HINT_KEEP') }}</li>
      </ul>
    </div>
  </Dialog>
</template>
