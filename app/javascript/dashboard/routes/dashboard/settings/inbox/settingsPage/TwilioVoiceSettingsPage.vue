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

// "Ligações" tab of a Twilio inbox, only phone and voice settings, in this order:
// number, account and recording; key menu; AI voice (greeting, voice, limits);
// the URLs to paste in the Twilio console. Who answers (AI agent or the team)
// is chosen in the "Quem atende" tab. Secrets are never shown: blank keeps the stored value.
const props = defineProps({
  inbox: { type: Object, required: true },
});
const emit = defineEmits(['openWhoAnswers']);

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
  <div class="flex flex-col gap-10 py-6">
    <section id="inbox-section-twilio-number" class="scroll-mt-4">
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
    </section>

    <!-- The menu comes before the AI voice: with a menu on, the menu answers first and the AI only through a key. -->
    <section id="inbox-section-twilio-menu" class="scroll-mt-4">
      <TwilioVoiceMenuSettings :inbox="inbox" />
    </section>

    <section id="inbox-section-twilio-ai-voice" class="scroll-mt-4">
      <TwilioVoiceAiSettings
        :inbox="inbox"
        @open-who-answers="emit('openWhoAnswers')"
      />
    </section>

    <section
      id="inbox-section-twilio-urls"
      class="flex flex-col gap-3 scroll-mt-4"
    >
      <h3 class="text-base font-medium text-n-slate-12">
        {{ t('TWILIO_VOICE_CALL.CHANNEL.WEBHOOKS.TITLE') }}
      </h3>
      <TwilioVoiceWebhookUrls :urls="inbox.twilio_voice_webhook_urls" />
    </section>
  </div>
</template>
