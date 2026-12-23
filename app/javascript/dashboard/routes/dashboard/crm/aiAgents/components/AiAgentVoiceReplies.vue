<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAdmin } from 'dashboard/composables/useAdmin';
import CrmAiAPI from 'dashboard/api/crmAi';
import {
  localeTag,
  providerName,
  voiceErrorLabel,
} from '../../../settings/crmAi/helpers';
import {
  AI_SETTINGS_ROUTE,
  VOICE_MODES,
  VOICE_SPEEDS,
  readyVoiceProviders,
  voiceProviderInfo,
} from '../helpers';

// Respostas em áudio: whether this agent answers with a voice, with which
// service, voice and speed. The keys are in Configurações da IA; a missing key
// never blocks saving (the agent answers in text and Execuções says why).
const props = defineProps({
  // The CRM AI settings endpoint, or null while it loads.
  aiSettings: { type: Object, default: null },
  // The saved agent; a new one has none and cannot play a sample yet.
  agentId: { type: [Number, String], default: null },
  fieldClass: { type: String, default: '' },
});
const form = defineModel({ type: Object, required: true });

const { t, locale } = useI18n();
const { accountScopedRoute } = useAccount();
// The AI settings stay with administrators: the roles with ai_agent_manage
// see the warning without the link.
const { isAdmin } = useAdmin();

const MODE_TEXTS = {
  off: () => t('CRM_AI_AGENTS.VOICE.MODES.OFF'),
  when_audio: () => t('CRM_AI_AGENTS.VOICE.MODES.WHEN_AUDIO'),
  always: () => t('CRM_AI_AGENTS.VOICE.MODES.ALWAYS'),
};

const isOn = computed(() => (form.value.voice_reply || 'off') !== 'off');
const ready = computed(() => readyVoiceProviders(props.aiSettings));
const settingsLoaded = computed(() => Boolean(props.aiSettings));
const provider = computed(() => form.value.voice_provider || '');
const providerReady = computed(() => ready.value.includes(provider.value));
const providerInfo = computed(() =>
  voiceProviderInfo(props.aiSettings, provider.value)
);
const defaultVoice = computed(() => providerInfo.value?.default_voice || null);

// A saved service that lost its key stays visible, marked, so nothing changes
// without the person seeing it.
const providerOptions = computed(() => {
  const list = ready.value.map(id => ({
    value: id,
    label: providerName(id),
    disabled: false,
  }));
  if (!provider.value || providerReady.value) return list;
  return [
    {
      value: provider.value,
      label: t('CRM_AI_AGENTS.VOICE.PROVIDER_OFF', {
        provider: providerName(provider.value),
      }),
      disabled: true,
    },
    ...list,
  ];
});

const problem = computed(() => {
  if (!isOn.value || !settingsLoaded.value) return null;
  if (!ready.value.length) return 'NO_PROVIDER';
  if (provider.value && !providerReady.value) return 'PROVIDER_LOST';
  return null;
});

// Voices of the chosen service, read once per service while the page is open.
const voices = ref({});
const voicesState = ref({});
const voicesError = ref({});
// After the person picks a service, its first voice is chosen when it has no
// default one.
const pickFirstVoice = ref(false);

const voiceList = computed(() => voices.value[provider.value] || []);
// A service with several models (OpenRouter) sends each voice with its model
// (group) and price: the select shows one group per model, with its price.
const formatPrice = price =>
  new Intl.NumberFormat(localeTag(locale.value), {
    minimumFractionDigits: 2,
    maximumFractionDigits: 3,
  }).format(price);
const groupLabel = voice => {
  const price = Number(voice.price_per_thousand);
  if (!voice.price_per_thousand || Number.isNaN(price)) return voice.group;
  return t('CRM_AI_AGENTS.VOICE.VOICE_GROUP', {
    model: voice.group,
    price: formatPrice(price),
  });
};
const voiceGroups = computed(() => {
  const groups = [];
  voiceList.value.forEach(voice => {
    const key = voice.group || '';
    let group = groups.find(item => item.key === key);
    if (!group) {
      group = { key, label: key ? groupLabel(voice) : '', voices: [] };
      groups.push(group);
    }
    group.voices.push(voice);
  });
  return groups;
});
const loadState = computed(() => voicesState.value[provider.value] || 'idle');

const pickVoice = () => {
  if (!pickFirstVoice.value || form.value.voice_id) return;
  pickFirstVoice.value = false;
  const fallback = defaultVoice.value ? '' : voiceList.value[0]?.id;
  if (fallback) form.value.voice_id = fallback;
};

const loadVoices = async (force = false) => {
  const id = provider.value;
  if (!id || !providerReady.value) return;
  if (!force && ['loading', 'done'].includes(voicesState.value[id])) {
    pickVoice();
    return;
  }
  voicesState.value = { ...voicesState.value, [id]: 'loading' };
  try {
    const { data } = await CrmAiAPI.getVoices(id);
    voices.value = { ...voices.value, [id]: data?.voices || [] };
    voicesError.value = { ...voicesError.value, [id]: data?.error_code };
    voicesState.value = {
      ...voicesState.value,
      [id]: data?.error_code ? 'error' : 'done',
    };
  } catch (error) {
    voicesError.value = {
      ...voicesError.value,
      [id]: error?.response?.data?.error_code || 'unavailable',
    };
    voicesState.value = { ...voicesState.value, [id]: 'error' };
  }
  if (id === provider.value) pickVoice();
};

watch(
  () => [provider.value, isOn.value, providerReady.value],
  () => {
    if (isOn.value) loadVoices();
  },
  { immediate: true }
);

// Turning the replies on picks the first service with a key.
watch(isOn, on => {
  if (on && !provider.value && ready.value.length) {
    pickFirstVoice.value = true;
    form.value.voice_provider = ready.value[0];
  }
});

const savedVoiceMissing = computed(
  () =>
    form.value.voice_id &&
    loadState.value === 'done' &&
    !voiceList.value.some(item => item.id === form.value.voice_id)
);
// A closed select cuts a long name on a phone: the chosen voice is repeated
// below it in full, with its description.
const chosenVoice = computed(() =>
  voiceList.value.find(item => item.id === form.value.voice_id)
);
// A service or a model without a speed setting reads at its own pace.
const hasSpeed = computed(
  () =>
    providerInfo.value?.speed !== false && chosenVoice.value?.speed !== false
);

const onProviderChange = () => {
  form.value.voice_id = '';
  if (!hasSpeed.value) form.value.voice_speed = null;
  pickFirstVoice.value = true;
};

const chosenVoiceText = computed(() => {
  const voice = chosenVoice.value;
  if (!voice) return '';
  if (voice.group) return `${voice.name} · ${groupLabel(voice)}`;
  return voice.description
    ? `${voice.name} · ${voice.description}`
    : voice.name;
});
const defaultVoiceName = computed(() => {
  const found = voiceList.value.find(item => item.id === defaultVoice.value);
  return found?.name || defaultVoice.value;
});

const speedLabel = speed =>
  Number(speed) === 1
    ? t('CRM_AI_AGENTS.VOICE.SPEED_NORMAL')
    : t('CRM_AI_AGENTS.VOICE.SPEED_VALUE', {
        speed: String(speed).replace('.', ','),
      });

// Ouvir exemplo: a paid call, only when the person clicks.
const sampling = ref(false);
const sample = ref(null);
const sampleError = ref('');
const canSample = computed(
  () =>
    Boolean(props.agentId) &&
    providerReady.value &&
    Boolean(form.value.voice_id || defaultVoice.value) &&
    !sampling.value
);
watch(
  () => [provider.value, form.value.voice_id, form.value.voice_speed],
  () => {
    sample.value = null;
    sampleError.value = '';
  }
);
const playSample = async () => {
  if (!canSample.value) return;
  sampling.value = true;
  sample.value = null;
  sampleError.value = '';
  try {
    const { data } = await CrmAiAPI.voiceSample({
      agentId: props.agentId,
      provider: provider.value,
      voiceId: form.value.voice_id,
      speed: form.value.voice_speed,
    });
    if (data?.ok) {
      sample.value = `data:${data.content_type};base64,${data.audio}`;
    } else {
      sampleError.value = voiceErrorLabel(t, data?.error_code || 'unavailable');
    }
  } catch (error) {
    sampleError.value = voiceErrorLabel(
      t,
      error?.response?.data?.error_code || 'unavailable'
    );
  } finally {
    sampling.value = false;
  }
};
</script>

<template>
  <section class="flex flex-col gap-2 min-w-0" data-testid="ai-agent-voice">
    <h2 class="mb-0 text-sm font-medium text-n-slate-12">
      {{ t('CRM_AI_AGENTS.VOICE.TITLE') }}
    </h2>
    <p class="mb-0 text-xs text-n-slate-11 break-words">
      {{ t('CRM_AI_AGENTS.VOICE.HELP') }}
    </p>
    <ul
      role="radiogroup"
      :aria-label="t('CRM_AI_AGENTS.VOICE.TITLE')"
      class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
    >
      <li v-for="mode in VOICE_MODES" :key="mode">
        <label
          :data-testid="`ai-agent-voice-${mode}`"
          class="flex items-start gap-3 px-3 py-2 text-sm cursor-pointer text-n-slate-12"
        >
          <input
            v-model="form.voice_reply"
            type="radio"
            name="ai-agent-voice-reply"
            :value="mode"
            class="mt-0.5 shrink-0"
          />
          <span class="min-w-0 break-words">
            {{ MODE_TEXTS[mode]() }}
          </span>
        </label>
      </li>
    </ul>

    <div
      v-if="problem"
      role="status"
      data-testid="ai-agent-voice-problem"
      class="flex flex-col items-start gap-2 px-4 py-3 text-sm rounded-xl bg-n-amber-3 text-n-amber-12"
    >
      <p class="mb-0 break-words">
        {{
          problem === 'NO_PROVIDER'
            ? t('CRM_AI_AGENTS.VOICE.NO_PROVIDER')
            : t('CRM_AI_AGENTS.VOICE.PROVIDER_LOST')
        }}
      </p>
      <router-link
        v-if="isAdmin"
        data-testid="ai-agent-voice-link"
        :to="accountScopedRoute(AI_SETTINGS_ROUTE, {}, { tab: 'voice' })"
        class="font-medium underline text-n-amber-12"
      >
        {{ t('CRM_AI_AGENTS.VOICE.LINK') }}
      </router-link>
    </div>

    <template v-if="isOn && providerOptions.length">
      <label class="flex flex-col gap-1 text-sm text-n-slate-12 min-w-0">
        {{ t('CRM_AI_AGENTS.VOICE.PROVIDER') }}
        <select
          v-model="form.voice_provider"
          data-testid="ai-agent-voice-provider"
          class="ltr:pr-6 rtl:pl-6"
          :class="fieldClass"
          @change="onProviderChange"
        >
          <option value="" disabled>
            {{ t('CRM_AI_AGENTS.VOICE.CHOOSE_PROVIDER') }}
          </option>
          <option
            v-for="option in providerOptions"
            :key="option.value"
            :value="option.value"
            :disabled="option.disabled"
          >
            {{ option.label }}
          </option>
        </select>
      </label>

      <template v-if="providerReady">
        <label class="flex flex-col gap-1 text-sm text-n-slate-12 min-w-0">
          {{ t('CRM_AI_AGENTS.VOICE.VOICE') }}
          <select
            v-model="form.voice_id"
            data-testid="ai-agent-voice-id"
            class="ltr:pr-6 rtl:pl-6"
            :class="fieldClass"
            :disabled="loadState === 'loading'"
          >
            <option value="" :disabled="!defaultVoice">
              {{
                defaultVoice
                  ? t('CRM_AI_AGENTS.VOICE.DEFAULT_VOICE', {
                      voice: defaultVoiceName,
                    })
                  : t('CRM_AI_AGENTS.VOICE.CHOOSE_VOICE')
              }}
            </option>
            <option v-if="savedVoiceMissing" :value="form.voice_id">
              {{
                t('CRM_AI_AGENTS.VOICE.SAVED_VOICE', { voice: form.voice_id })
              }}
            </option>
            <template v-for="group in voiceGroups" :key="group.key">
              <optgroup
                v-if="group.key"
                :label="group.label"
                data-testid="ai-agent-voice-group"
              >
                <option
                  v-for="voice in group.voices"
                  :key="voice.id"
                  :value="voice.id"
                >
                  {{ voice.name }}
                </option>
              </optgroup>
              <template v-else>
                <option
                  v-for="voice in group.voices"
                  :key="voice.id"
                  :value="voice.id"
                >
                  {{ voice.name }}
                </option>
              </template>
            </template>
          </select>
        </label>
        <p
          v-if="chosenVoiceText"
          class="mb-0 text-xs text-n-slate-11 break-words"
          data-testid="ai-agent-voice-chosen"
        >
          {{ chosenVoiceText }}
        </p>
        <p
          v-if="loadState === 'loading'"
          role="status"
          class="mb-0 text-xs text-n-slate-11"
          data-testid="ai-agent-voice-loading"
        >
          {{ t('CRM_AI_AGENTS.VOICE.VOICES_LOADING') }}
        </p>
        <div
          v-else-if="loadState === 'error'"
          role="status"
          class="flex flex-wrap items-center gap-2 text-xs text-n-ruby-11 min-w-0"
          data-testid="ai-agent-voice-error"
        >
          <span class="min-w-0 break-words">
            {{
              t('CRM_AI_AGENTS.VOICE.VOICES_ERROR', {
                reason: voiceErrorLabel(t, voicesError[provider]),
              })
            }}
          </span>
          <button
            type="button"
            class="font-medium underline text-n-slate-12"
            data-testid="ai-agent-voice-retry"
            @click="loadVoices(true)"
          >
            {{ t('CRM_AI_AGENTS.VOICE.RETRY') }}
          </button>
        </div>
        <p
          v-else-if="loadState === 'done' && !voiceList.length"
          role="status"
          class="mb-0 text-xs text-n-slate-11 break-words"
          data-testid="ai-agent-voice-empty"
        >
          {{
            t('CRM_AI_AGENTS.VOICE.VOICES_EMPTY', {
              provider: providerName(provider),
            })
          }}
        </p>

        <label
          v-if="hasSpeed"
          class="flex flex-col gap-1 text-sm text-n-slate-12 min-w-0"
        >
          {{ t('CRM_AI_AGENTS.VOICE.SPEED') }}
          <select
            v-model.number="form.voice_speed"
            data-testid="ai-agent-voice-speed"
            class="ltr:pr-6 rtl:pl-6"
            :class="fieldClass"
          >
            <option v-for="speed in VOICE_SPEEDS" :key="speed" :value="speed">
              {{ speedLabel(speed) }}
            </option>
          </select>
        </label>

        <div class="flex flex-col items-start gap-2 min-w-0">
          <button
            type="button"
            data-testid="ai-agent-voice-sample"
            class="px-3 py-1.5 text-sm font-medium rounded-lg outline outline-1 -outline-offset-1 outline-n-weak text-n-slate-12 hover:bg-n-alpha-2 disabled:opacity-50 disabled:cursor-not-allowed"
            :disabled="!canSample"
            @click="playSample"
          >
            {{ t('CRM_AI_AGENTS.VOICE.SAMPLE') }}
          </button>
          <p class="mb-0 text-xs text-n-slate-11 break-words">
            {{
              agentId
                ? t('CRM_AI_AGENTS.VOICE.SAMPLE_COST')
                : t('CRM_AI_AGENTS.VOICE.SAMPLE_SAVE_FIRST')
            }}
          </p>
          <audio
            v-if="sample"
            controls
            autoplay
            class="w-full max-w-sm"
            :src="sample"
            :aria-label="t('CRM_AI_AGENTS.VOICE.SAMPLE_PLAYER')"
            data-testid="ai-agent-voice-player"
          />
          <p
            v-if="sampleError"
            role="status"
            class="mb-0 text-xs text-n-ruby-11 break-words"
            data-testid="ai-agent-voice-sample-error"
          >
            {{ t('CRM_AI_AGENTS.VOICE.SAMPLE_ERROR', { reason: sampleError }) }}
          </p>
        </div>
      </template>
    </template>

    <ul
      v-if="isOn"
      class="flex flex-col gap-1 pl-4 m-0 text-xs list-disc text-n-slate-11"
      data-testid="ai-agent-voice-notes"
    >
      <li class="break-words">{{ t('CRM_AI_AGENTS.VOICE.CHANNELS') }}</li>
      <li class="break-words">{{ t('CRM_AI_AGENTS.VOICE.COST') }}</li>
      <li
        v-if="provider === 'openrouter'"
        class="break-words"
        data-testid="ai-agent-voice-mp3"
      >
        {{ t('CRM_AI_AGENTS.VOICE.MP3_NOTE') }}
      </li>
    </ul>
  </section>
</template>
