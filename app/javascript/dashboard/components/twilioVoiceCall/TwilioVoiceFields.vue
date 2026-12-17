<script setup>
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import NextInput from 'dashboard/components-next/input/Input.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import {
  RING_SECONDS_MAX,
  RING_SECONDS_MIN,
} from 'dashboard/components/twilioVoiceCall/twilioVoiceForm';

// Credential and call fields of a "Ligação (Twilio)" inbox (create page and settings tab).
const props = defineProps({
  errors: { type: Object, default: () => ({}) },
  creating: { type: Boolean, default: true },
  disabled: { type: Boolean, default: false },
});

const form = defineModel({ type: Object, required: true });

const { t } = useI18n();
const visibleSecrets = ref({});

const TEXT_FIELDS = [
  'phone_number',
  'account_sid',
  'auth_token',
  'api_key_sid',
  'api_key_secret',
  'twiml_app_sid',
];
const SECRET_FIELDS = ['auth_token', 'api_key_secret'];

const isSecret = key => SECRET_FIELDS.includes(key);

const fieldKey = key => `TWILIO_VOICE_CALL.CHANNEL.FIELDS.${key.toUpperCase()}`;

const fieldMessage = key => {
  if (props.errors[key]) return t(`${fieldKey(key)}.ERROR`);
  if (isSecret(key) && !props.creating) {
    return t('TWILIO_VOICE_CALL.CHANNEL.KEEP_SECRET');
  }
  return t(`${fieldKey(key)}.HELP`);
};

const toggleSecret = key => {
  visibleSecrets.value = {
    ...visibleSecrets.value,
    [key]: !visibleSecrets.value[key],
  };
};
</script>

<template>
  <div class="flex flex-col gap-4">
    <div v-for="key in TEXT_FIELDS" :key="key" class="relative">
      <NextInput
        :id="`twilio-voice-${key}`"
        v-model="form[key]"
        :type="isSecret(key) && !visibleSecrets[key] ? 'password' : 'text'"
        :label="t(`${fieldKey(key)}.LABEL`)"
        :placeholder="t(`${fieldKey(key)}.PLACEHOLDER`)"
        :message-type="errors[key] ? 'error' : 'info'"
        :custom-input-class="{ '!pe-12': isSecret(key) }"
        :disabled="disabled"
        autocomplete="off"
        :data-test-id="`twilio-voice-${key}`"
      />
      <NextButton
        v-if="isSecret(key)"
        type="button"
        class="absolute end-1 top-8"
        :icon="visibleSecrets[key] ? 'i-lucide-eye-off' : 'i-lucide-eye'"
        :aria-label="
          visibleSecrets[key]
            ? t('TWILIO_VOICE_CALL.CHANNEL.HIDE_SECRET')
            : t('TWILIO_VOICE_CALL.CHANNEL.SHOW_SECRET')
        "
        slate
        ghost
        sm
        @click="toggleSecret(key)"
      />
      <p
        class="mt-1 mb-0 text-label-small break-words"
        :class="errors[key] ? 'text-n-ruby-9' : 'text-n-slate-11'"
        :data-test-id="`twilio-voice-${key}-message`"
      >
        {{ fieldMessage(key) }}
      </p>
    </div>

    <div>
      <NextInput
        id="twilio-voice-ring_seconds"
        v-model="form.ring_seconds"
        type="number"
        :min="String(RING_SECONDS_MIN)"
        :max="String(RING_SECONDS_MAX)"
        :label="t('TWILIO_VOICE_CALL.CHANNEL.FIELDS.RING_SECONDS.LABEL')"
        :message-type="errors.ring_seconds ? 'error' : 'info'"
        :disabled="disabled"
        data-test-id="twilio-voice-ring_seconds"
      />
      <p
        class="mt-1 mb-0 text-label-small break-words"
        :class="errors.ring_seconds ? 'text-n-ruby-9' : 'text-n-slate-11'"
        data-test-id="twilio-voice-ring_seconds-message"
      >
        {{ fieldMessage('ring_seconds') }}
      </p>
    </div>

    <div
      class="flex items-start justify-between gap-4 rounded-xl border border-n-weak p-4"
    >
      <div class="flex flex-col gap-1 min-w-0">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('TWILIO_VOICE_CALL.CHANNEL.FIELDS.RECORDING.LABEL') }}
        </span>
        <span class="text-sm text-n-slate-11">
          {{ t('TWILIO_VOICE_CALL.CHANNEL.FIELDS.RECORDING.HELP') }}
        </span>
      </div>
      <Switch
        v-model="form.recording_enabled"
        :disabled="disabled"
        data-test-id="twilio-voice-recording"
      />
    </div>
  </div>
</template>
