<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import NextButton from 'dashboard/components-next/button/Button.vue';
import TwilioVoiceFields from 'dashboard/components/twilioVoiceCall/TwilioVoiceFields.vue';
import TwilioVoiceWebhookUrls from 'dashboard/components/twilioVoiceCall/TwilioVoiceWebhookUrls.vue';
import TwilioVoiceAiSettings from 'dashboard/components/twilioVoiceCall/TwilioVoiceAiSettings.vue';
import TwilioVoiceMenuSettings from 'dashboard/components/twilioVoiceCall/TwilioVoiceMenuSettings.vue';
import { useTwilioVoiceOrigins } from 'dashboard/composables/useTwilioVoiceCall';
import {
  twilioVoiceChannelParams,
  twilioVoiceFormErrors,
  twilioVoiceFormFromInbox,
} from 'dashboard/components/twilioVoiceCall/twilioVoiceForm';

// "Ligação (Twilio)" tab of an inbox: credentials, ring time, recording, the URLs to
// paste in the Twilio console and "Atendimento por voz com IA". Secrets are never shown: blank keeps the stored value.
const props = defineProps({
  inbox: { type: Object, required: true },
});

const { t } = useI18n();
const store = useStore();
const { loadOrigins } = useTwilioVoiceOrigins();

const form = ref(twilioVoiceFormFromInbox(props.inbox));
const touched = ref(false);
const saving = ref(false);

watch(
  () => props.inbox,
  inbox => {
    form.value = twilioVoiceFormFromInbox(inbox);
    touched.value = false;
  }
);

const errors = computed(() =>
  touched.value ? twilioVoiceFormErrors(form.value, { creating: false }) : {}
);

const save = async () => {
  touched.value = true;
  if (Object.keys(errors.value).length) return;

  saving.value = true;
  try {
    await store.dispatch('inboxes/updateInbox', {
      id: props.inbox.id,
      formData: false,
      channel: twilioVoiceChannelParams(form.value, { creating: false }),
    });
    loadOrigins({ force: true });
    useAlert(t('TWILIO_VOICE_CALL.CHANNEL.SAVED'));
  } catch (error) {
    useAlert(error?.message || t('TWILIO_VOICE_CALL.CHANNEL.SAVE_ERROR'));
  } finally {
    saving.value = false;
  }
};
</script>

<template>
  <div class="flex flex-col gap-8 py-6">
    <section class="flex flex-col gap-3">
      <h3 class="text-base font-medium text-n-slate-12">
        {{ t('TWILIO_VOICE_CALL.CHANNEL.WEBHOOKS.TITLE') }}
      </h3>
      <TwilioVoiceWebhookUrls :urls="inbox.twilio_voice_webhook_urls" />
    </section>

    <form
      class="flex flex-col gap-4"
      data-test-id="twilio-voice-settings-form"
      @submit.prevent="save"
    >
      <h3 class="text-base font-medium text-n-slate-12">
        {{ t('TWILIO_VOICE_CALL.CHANNEL.CREDENTIALS') }}
      </h3>
      <TwilioVoiceFields
        v-model="form"
        :errors="errors"
        :creating="false"
        :disabled="saving"
      />
      <NextButton
        type="submit"
        class="self-start"
        :label="t('TWILIO_VOICE_CALL.CHANNEL.SAVE')"
        :is-loading="saving"
        :disabled="saving"
        data-test-id="twilio-voice-save"
      />
    </form>

    <!-- The menu comes before the AI: with a menu on, the menu answers first and the AI only through a key. -->
    <TwilioVoiceMenuSettings :inbox="inbox" />

    <TwilioVoiceAiSettings :inbox="inbox" />
  </div>
</template>
