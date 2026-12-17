<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import PageHeader from '../../SettingsSubPageHeader.vue';
import NextInput from 'dashboard/components-next/input/Input.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import TwilioVoiceFields from 'dashboard/components/twilioVoiceCall/TwilioVoiceFields.vue';
import { useTwilioVoiceOrigins } from 'dashboard/composables/useTwilioVoiceCall';
import {
  emptyTwilioVoiceForm,
  twilioVoiceChannelParams,
  twilioVoiceFormErrors,
} from 'dashboard/components/twilioVoiceCall/twilioVoiceForm';

// New "Ligação (Twilio)" inbox: one Twilio number with its own credentials.
// An account can have as many of these inboxes as it has numbers.
const { t } = useI18n();
const store = useStore();
const router = useRouter();
const uiFlags = useMapGetter('inboxes/getUIFlags');
const { loadOrigins } = useTwilioVoiceOrigins();

const name = ref('');
const form = ref(emptyTwilioVoiceForm());
const touched = ref(false);

const errors = computed(() => {
  if (!touched.value) return {};
  const result = twilioVoiceFormErrors(form.value, { creating: true });
  if (!name.value.trim()) result.name = true;
  return result;
});

const createChannel = async () => {
  touched.value = true;
  if (Object.keys(errors.value).length) return;

  try {
    const inbox = await store.dispatch('inboxes/createChannel', {
      name: name.value.trim(),
      channel: {
        type: 'twilio_voice',
        ...twilioVoiceChannelParams(form.value, { creating: true }),
      },
    });
    // The new number shows up in "Ligar" right away.
    loadOrigins({ force: true });
    router.replace({
      name: 'settings_inboxes_add_agents',
      params: { page: 'new', inbox_id: inbox.id },
    });
  } catch (error) {
    useAlert(error?.message || t('TWILIO_VOICE_CALL.CHANNEL.CREATE_ERROR'));
  }
};
</script>

<template>
  <div class="h-full w-full p-6 col-span-6">
    <PageHeader
      :header-title="t('TWILIO_VOICE_CALL.CHANNEL.TITLE')"
      :header-content="t('TWILIO_VOICE_CALL.CHANNEL.DESC')"
    />
    <ol
      class="flex flex-col gap-1 !mb-6 text-sm text-n-slate-11 list-decimal ltr:pl-5 rtl:pr-5 max-w-2xl"
    >
      <li>{{ t('TWILIO_VOICE_CALL.CHANNEL.STEPS.NUMBER') }}</li>
      <li>{{ t('TWILIO_VOICE_CALL.CHANNEL.STEPS.API_KEY') }}</li>
      <li>{{ t('TWILIO_VOICE_CALL.CHANNEL.STEPS.TWIML_APP') }}</li>
      <li>{{ t('TWILIO_VOICE_CALL.CHANNEL.STEPS.WEBHOOKS') }}</li>
    </ol>
    <form
      class="flex flex-col gap-4 max-w-2xl"
      data-test-id="twilio-voice-form"
      @submit.prevent="createChannel"
    >
      <NextInput
        id="twilio-voice-name"
        v-model="name"
        :label="t('TWILIO_VOICE_CALL.CHANNEL.FIELDS.NAME.LABEL')"
        :placeholder="t('TWILIO_VOICE_CALL.CHANNEL.FIELDS.NAME.PLACEHOLDER')"
        :message="
          errors.name ? t('TWILIO_VOICE_CALL.CHANNEL.FIELDS.NAME.ERROR') : ''
        "
        :message-type="errors.name ? 'error' : 'info'"
        data-test-id="twilio-voice-name"
      />
      <TwilioVoiceFields v-model="form" :errors="errors" creating />
      <div class="w-full mt-2">
        <NextButton
          :is-loading="uiFlags.isCreating"
          type="submit"
          solid
          blue
          :label="t('TWILIO_VOICE_CALL.CHANNEL.SUBMIT')"
          data-test-id="twilio-voice-submit"
        />
      </div>
    </form>
  </div>
</template>
