<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import NextButton from 'dashboard/components-next/button/Button.vue';
import NextInput from 'dashboard/components-next/input/Input.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import InboxesAPI from 'dashboard/api/inboxes';
import TwilioVoiceAiBrowserTest from './TwilioVoiceAiBrowserTest.vue';
import {
  AI_VOICE_LIMITS,
  AI_VOICE_VOICES,
  aiVoiceFormErrors,
  aiVoiceFormFromInbox,
  aiVoiceSettingsParams,
} from './twilioVoiceAiForm';

// "Voz da IA" of a "Ligação (Twilio)" inbox (TwilioVoice::Ai::Settings on the server): how the AI talks on the
// phone. Whether it answers, and which agent, is chosen only in "Quem atende" (BotConfiguration): this form only
// shows who that is, with a link there, and never a second switch or agent picker. The link emits openWhoAnswers:
// the settings page is the same route for every tab, so the page switches the tab itself.
const props = defineProps({
  inbox: { type: Object, required: true },
});
const emit = defineEmits(['openWhoAnswers']);

const { t } = useI18n();
const store = useStore();

const form = ref(aiVoiceFormFromInbox(props.inbox));
// { name } of the agent or router of "Quem atende", null for "Nenhum", undefined while unknown.
const answeredBy = ref(undefined);
const saving = ref(false);
const touched = ref(false);

watch(
  () => props.inbox,
  inbox => {
    form.value = aiVoiceFormFromInbox(inbox);
    touched.value = false;
  }
);

const errors = computed(() =>
  touched.value ? aiVoiceFormErrors(form.value) : {}
);

const fieldClass =
  'w-full px-3 py-2 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12 focus:outline-none focus:border-n-brand';

// The AI agents module off, or no access: only says where it is chosen.
const loadWhoAnswers = async () => {
  try {
    const { data } = await InboxesAPI.getAiAgents(props.inbox.id);
    const { answered_by: chosen, agents = [], routers = [] } = data.payload;
    const list = chosen?.type === 'router' ? routers : agents;
    answeredBy.value = chosen
      ? list.find(item => item.id === chosen.id) || { name: '' }
      : null;
  } catch (error) {
    answeredBy.value = undefined;
  }
};

const save = async () => {
  touched.value = true;
  if (Object.keys(errors.value).length) return;

  saving.value = true;
  try {
    await store.dispatch('inboxes/updateInbox', {
      id: props.inbox.id,
      formData: false,
      channel: { ai_voice_settings: aiVoiceSettingsParams(form.value) },
    });
    useAlert(t('TWILIO_VOICE_CALL.AI.SAVED'));
  } catch (error) {
    useAlert(error?.message || t('TWILIO_VOICE_CALL.AI.SAVE_ERROR'));
  } finally {
    saving.value = false;
  }
};

onMounted(loadWhoAnswers);
</script>

<template>
  <form
    class="flex flex-col gap-4"
    data-test-id="twilio-voice-ai-form"
    @submit.prevent="save"
  >
    <div class="flex flex-col gap-1">
      <h3 class="text-base font-medium text-n-slate-12">
        {{ t('TWILIO_VOICE_CALL.AI.TITLE') }}
      </h3>
      <p class="mb-0 text-sm text-n-slate-11 break-words">
        {{ t('TWILIO_VOICE_CALL.AI.DESCRIPTION') }}
      </p>
    </div>

    <div
      data-test-id="twilio-voice-ai-who"
      class="flex flex-wrap items-center gap-3 p-3 text-sm rounded-xl"
      :class="
        answeredBy === null
          ? 'bg-n-amber-3 text-n-amber-12'
          : 'bg-n-alpha-black2 text-n-slate-12'
      "
    >
      <span class="flex-1 min-w-48 break-words">
        <template v-if="answeredBy">
          {{ t('TWILIO_VOICE_CALL.AI.WHO.CHOSEN', { name: answeredBy.name }) }}
        </template>
        <template v-else-if="answeredBy === null">
          {{ t('TWILIO_VOICE_CALL.AI.WHO.NONE') }}
        </template>
        <template v-else>
          {{ t('TWILIO_VOICE_CALL.AI.WHO.UNKNOWN') }}
        </template>
      </span>
      <button
        type="button"
        data-test-id="twilio-voice-ai-who-link"
        class="text-sm font-medium underline shrink-0"
        @click="emit('openWhoAnswers')"
      >
        {{
          answeredBy === null
            ? t('TWILIO_VOICE_CALL.AI.WHO.CHOOSE')
            : t('TWILIO_VOICE_CALL.AI.WHO.CHANGE')
        }}
      </button>
    </div>

    <TextArea
      id="twilio-voice-ai-greeting"
      v-model="form.greeting"
      :label="t('TWILIO_VOICE_CALL.AI.GREETING.LABEL')"
      :placeholder="t('TWILIO_VOICE_CALL.AI.GREETING.PLACEHOLDER')"
      :max-length="AI_VOICE_LIMITS.greeting"
      :disabled="saving"
      show-character-count
      data-test-id="twilio-voice-ai-greeting"
    />

    <label class="flex flex-col gap-1 text-sm text-n-slate-12">
      {{ t('TWILIO_VOICE_CALL.AI.VOICE.LABEL') }}
      <select
        v-model="form.voice"
        :class="fieldClass"
        :disabled="saving"
        data-test-id="twilio-voice-ai-voice"
      >
        <option v-for="voice in AI_VOICE_VOICES" :key="voice" :value="voice">
          {{ voice }}
        </option>
      </select>
    </label>

    <div class="grid grid-cols-1 gap-4 sm:grid-cols-2">
      <div>
        <NextInput
          id="twilio-voice-ai-max-minutes"
          v-model="form.max_minutes"
          type="number"
          :min="String(AI_VOICE_LIMITS.minMinutes)"
          :max="String(AI_VOICE_LIMITS.maxMinutes)"
          :label="t('TWILIO_VOICE_CALL.AI.MAX_MINUTES.LABEL')"
          :message-type="errors.max_minutes ? 'error' : 'info'"
          :disabled="saving"
          data-test-id="twilio-voice-ai-max-minutes"
        />
        <p
          class="mt-1 mb-0 text-label-small break-words"
          :class="errors.max_minutes ? 'text-n-ruby-9' : 'text-n-slate-11'"
        >
          {{
            t('TWILIO_VOICE_CALL.AI.MAX_MINUTES.HELP', {
              min: AI_VOICE_LIMITS.minMinutes,
              max: AI_VOICE_LIMITS.maxMinutes,
            })
          }}
        </p>
      </div>
      <div>
        <NextInput
          id="twilio-voice-ai-max-cost"
          v-model="form.max_cost"
          type="number"
          step="0.01"
          :min="String(AI_VOICE_LIMITS.minCost)"
          :max="String(AI_VOICE_LIMITS.maxCost)"
          :label="t('TWILIO_VOICE_CALL.AI.MAX_COST.LABEL')"
          :message-type="errors.max_cost ? 'error' : 'info'"
          :disabled="saving"
          data-test-id="twilio-voice-ai-max-cost"
        />
        <p
          class="mt-1 mb-0 text-label-small break-words"
          :class="errors.max_cost ? 'text-n-ruby-9' : 'text-n-slate-11'"
        >
          {{
            t('TWILIO_VOICE_CALL.AI.MAX_COST.HELP', {
              min: AI_VOICE_LIMITS.minCost,
              max: AI_VOICE_LIMITS.maxCost,
            })
          }}
        </p>
      </div>
    </div>

    <div
      class="flex items-start justify-between gap-4 rounded-xl border border-n-weak p-4"
    >
      <div class="flex flex-col gap-1 min-w-0">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('TWILIO_VOICE_CALL.AI.TAKE_MESSAGE.LABEL') }}
        </span>
        <span class="text-sm text-n-slate-11 break-words">
          {{ t('TWILIO_VOICE_CALL.AI.TAKE_MESSAGE.HELP') }}
        </span>
      </div>
      <Switch
        v-model="form.take_message"
        :disabled="saving"
        data-test-id="twilio-voice-ai-take-message"
      />
    </div>

    <p class="mb-0 text-sm text-n-slate-11 break-words">
      {{ t('TWILIO_VOICE_CALL.AI.REQUIREMENTS') }}
    </p>
    <p class="mb-0 text-sm text-n-slate-11 break-words">
      {{ t('TWILIO_VOICE_CALL.AI.RECORDING') }}
    </p>

    <NextButton
      type="submit"
      class="self-start"
      :label="t('TWILIO_VOICE_CALL.AI.SAVE')"
      :is-loading="saving"
      :disabled="saving"
      data-test-id="twilio-voice-ai-save"
    />

    <TwilioVoiceAiBrowserTest :inbox-id="inbox.id" />
  </form>
</template>
