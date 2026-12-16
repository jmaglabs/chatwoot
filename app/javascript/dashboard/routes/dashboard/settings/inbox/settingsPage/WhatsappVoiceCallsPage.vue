<script setup>
import { onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import WhatsappVoiceCallsAPI from 'dashboard/api/whatsappVoiceCalls';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';

// "Receber ligações" switch of a WhatsApp Cloud API inbox, with the steps to turn Calling on at Meta.
const props = defineProps({
  inbox: {
    type: Object,
    default: () => ({}),
  },
});

const { t } = useI18n();
const isLoading = ref(true);
const isSaving = ref(false);
const enabled = ref(false);
const settings = ref({});

const STEPS = ['NUMBER', 'WEBHOOK', 'ENABLE', 'LIMITS', 'AGENTS'];
const ENABLE_CALLING_SNIPPET =
  'POST /<PHONE_NUMBER_ID>/settings {"calling":{"status":"ENABLED"}}';

const load = async () => {
  isLoading.value = true;
  try {
    const { data } = await WhatsappVoiceCallsAPI.getSettings(props.inbox.id);
    settings.value = data;
    enabled.value = !!data.enabled;
  } catch {
    useAlert(t('WHATSAPP_VOICE_CALL.SETTINGS.LOAD_ERROR'));
  } finally {
    isLoading.value = false;
  }
};

const save = async value => {
  enabled.value = value;
  isSaving.value = true;
  try {
    const { data } = await WhatsappVoiceCallsAPI.updateSettings(
      props.inbox.id,
      value
    );
    settings.value = data;
    enabled.value = !!data.enabled;
    useAlert(
      t(
        data.enabled
          ? 'WHATSAPP_VOICE_CALL.SETTINGS.ENABLED'
          : 'WHATSAPP_VOICE_CALL.SETTINGS.DISABLED'
      )
    );
  } catch {
    enabled.value = !value;
    useAlert(t('WHATSAPP_VOICE_CALL.SETTINGS.SAVE_ERROR'));
  } finally {
    isSaving.value = false;
  }
};

onMounted(load);
</script>

<template>
  <div class="flex flex-col gap-6 py-6">
    <Spinner v-if="isLoading" />
    <template v-else>
      <div
        class="flex items-start justify-between gap-4 rounded-xl border border-n-weak p-4"
      >
        <div class="flex flex-col gap-1">
          <h3 class="text-base font-medium text-n-slate-12">
            {{ t('WHATSAPP_VOICE_CALL.SETTINGS.TITLE') }}
          </h3>
          <p class="text-sm text-n-slate-11">
            {{ t('WHATSAPP_VOICE_CALL.SETTINGS.DESCRIPTION') }}
          </p>
        </div>
        <Switch
          :model-value="enabled"
          :disabled="isSaving"
          data-test-id="whatsapp-calls-switch"
          @update:model-value="save"
        />
      </div>

      <div class="flex flex-col gap-3">
        <h4 class="text-sm font-medium text-n-slate-12">
          {{ t('WHATSAPP_VOICE_CALL.SETTINGS.HOW_TO_TITLE') }}
        </h4>
        <ol class="flex flex-col gap-3 list-decimal ltr:pl-5 rtl:pr-5">
          <li v-for="step in STEPS" :key="step" class="text-sm text-n-slate-11">
            <span class="font-medium text-n-slate-12">
              {{ t(`WHATSAPP_VOICE_CALL.SETTINGS.STEPS.${step}.TITLE`) }}
            </span>
            {{ t(`WHATSAPP_VOICE_CALL.SETTINGS.STEPS.${step}.BODY`) }}
            <template v-if="step === 'WEBHOOK'">
              <span v-if="settings.embedded_signup" class="block mt-1">
                {{ t('WHATSAPP_VOICE_CALL.SETTINGS.STEPS.WEBHOOK.AUTOMATIC') }}
              </span>
              <code
                v-else-if="settings.webhook_url"
                class="block mt-1 break-all rounded bg-n-alpha-2 px-2 py-1 text-xs"
              >
                {{ settings.webhook_url }}
              </code>
            </template>
            <code
              v-if="step === 'ENABLE'"
              class="block mt-1 break-all rounded bg-n-alpha-2 px-2 py-1 text-xs"
            >
              {{ ENABLE_CALLING_SNIPPET }}
            </code>
          </li>
        </ol>
      </div>
    </template>
  </div>
</template>
