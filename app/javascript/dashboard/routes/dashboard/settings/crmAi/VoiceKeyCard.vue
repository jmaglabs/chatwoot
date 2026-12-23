<script setup>
import { computed, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmAiAPI from 'dashboard/api/crmAi';
import Input from 'dashboard/components-next/input/Input.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import { localeTag, providerName, voiceErrorLabel } from './helpers';

// The account's key of one voice service of the audio replies, with its price. The
// key is write-only: once saved only its last 4 characters come back. Turned off,
// the key stays saved and the agents reply in text. "Testar conexão" works with
// the key typed (before saving) or with the saved one, and costs nothing.
// everywhere: the OpenRouter card of the AI providers, the same key, which also
// serves the agents, the AI without agents, photos and audios: says what it
// unlocks and who uses it, with no voice price.
const props = defineProps({
  // One item of voice.providers (or, everywhere, of provider_status.providers)
  // of the CRM AI settings endpoint.
  provider: { type: Object, required: true },
  encryptionMissing: { type: Boolean, default: false },
  everywhere: { type: Boolean, default: false },
});
const emit = defineEmits(['updated']);
const { t, locale } = useI18n();

const isEditing = ref(false);
const isConfirmingRemove = ref(false);
const isSaving = ref(false);
const isTesting = ref(false);
const isRemoving = ref(false);
const isToggling = ref(false);
const saveError = ref('');
const testResult = ref(null);
const form = reactive({ apiKey: '' });

const name = computed(() => providerName(props.provider.id));
const hasKey = computed(() => Boolean(props.provider.key_present));

// Where the person creates the key of this service.
const WHERE_TEXTS = {
  elevenlabs: () => t('CRM_AI.VOICE.KEY.WHERE.ELEVENLABS'),
  inworld: () => t('CRM_AI.VOICE.KEY.WHERE.INWORLD'),
  deepgram: () => t('CRM_AI.VOICE.KEY.WHERE.DEEPGRAM'),
  openrouter: () => t('CRM_AI.VOICE.KEY.WHERE.OPENROUTER'),
};
const whereText = computed(() => WHERE_TEXTS[props.provider.id]?.() || '');

// Everything that stops if the key goes: agents, the AI without agents and the
// agents that speak with its voices.
const usedBy = computed(() => {
  if (!props.everywhere) return '';
  const names = (props.provider.agents || []).map(agent => agent.name);
  if (props.provider.agentless) names.push(t('CRM_AI.AGENTLESS.TITLE'));
  (props.provider.voice_agents || []).forEach(agent =>
    names.push(t('CRM_AI.OPENROUTER.VOICE_OF', { name: agent.name }))
  );
  (props.provider.media_agents || []).forEach(agent =>
    names.push(t('CRM_AI.OPENROUTER.MEDIA_OF', { name: agent.name }))
  );
  return names.join(', ');
});
const removeText = computed(() => {
  if (!props.everywhere) {
    return t('CRM_AI.VOICE.KEY.CONFIRM_REMOVE', { provider: name.value });
  }
  return usedBy.value
    ? t('CRM_AI.OPENROUTER.CONFIRM_REMOVE_USED', { names: usedBy.value })
    : t('CRM_AI.OPENROUTER.CONFIRM_REMOVE');
});

// Price of the service per 1.000 characters read, in US dollars (from the API).
// A service with models of different prices (OpenRouter) shows the range.
const formatPrice = price =>
  new Intl.NumberFormat(localeTag(locale.value), {
    minimumFractionDigits: 2,
    maximumFractionDigits: 3,
  }).format(price);
const priceText = computed(() => {
  if (props.everywhere) return '';
  const price = Number(props.provider.price_per_thousand);
  if (!props.provider.price_per_thousand || Number.isNaN(price)) return '';
  const max = Number(props.provider.price_per_thousand_max);
  if (max > price) {
    return t('CRM_AI.VOICE.PRICE_RANGE', {
      min: formatPrice(price),
      max: formatPrice(max),
    });
  }
  return t('CRM_AI.VOICE.PRICE', { price: formatPrice(price) });
});

const keyDate = computed(() => {
  const date = new Date(props.provider.key_updated_at || NaN);
  if (Number.isNaN(date.getTime())) return '';
  return new Intl.DateTimeFormat(localeTag(locale.value), {
    dateStyle: 'short',
  }).format(date);
});

const startEditing = () => {
  form.apiKey = '';
  saveError.value = '';
  testResult.value = null;
  isEditing.value = true;
};

// Cancel closes the form with what it showed: no red "A conexão falhou…" left behind.
const stopEditing = () => {
  form.apiKey = '';
  saveError.value = '';
  testResult.value = null;
  isEditing.value = false;
};

const save = async () => {
  if (isSaving.value) return;
  const apiKey = form.apiKey.trim();
  saveError.value = '';
  if (!apiKey) {
    saveError.value = t('CRM_AI.PROVIDER.NEED_KEY');
    return;
  }
  isSaving.value = true;
  try {
    const { data } = await CrmAiAPI.saveVoiceKey(props.provider.id, {
      api_key: apiKey,
    });
    stopEditing();
    useAlert(t('CRM_AI.PROVIDER.SAVED'));
    emit('updated', data);
  } catch (error) {
    saveError.value = error?.response?.data?.message || t('CRM_AI.SAVE_ERROR');
  } finally {
    isSaving.value = false;
  }
};

const testConnection = async () => {
  if (isTesting.value) return;
  isTesting.value = true;
  testResult.value = null;
  try {
    const typed = isEditing.value ? form.apiKey.trim() : '';
    const { data } = await CrmAiAPI.testVoiceConnection(
      props.provider.id,
      typed
    );
    testResult.value = data?.ok
      ? { ok: true, text: t('CRM_AI.PROVIDER.TEST_OK') }
      : {
          ok: false,
          text: t('CRM_AI.PROVIDER.TEST_FAILED', {
            reason: voiceErrorLabel(t, data?.error_code),
          }),
        };
  } catch (_) {
    testResult.value = { ok: false, text: t('CRM_AI.PROVIDER.TEST_ERROR') };
  } finally {
    isTesting.value = false;
  }
};

const toggle = async enabled => {
  if (isToggling.value) return;
  isToggling.value = true;
  try {
    const { data } = await CrmAiAPI.saveVoiceKey(props.provider.id, {
      enabled,
    });
    useAlert(
      enabled
        ? t('CRM_AI.WEB_SEARCH.KEY.TURNED_ON', { provider: name.value })
        : t('CRM_AI.WEB_SEARCH.KEY.TURNED_OFF', { provider: name.value })
    );
    emit('updated', data);
  } catch (error) {
    useAlert(error?.response?.data?.message || t('CRM_AI.SAVE_ERROR'));
  } finally {
    isToggling.value = false;
  }
};

const removeKey = async () => {
  if (isRemoving.value) return;
  isRemoving.value = true;
  try {
    const { data } = await CrmAiAPI.removeVoiceKey(props.provider.id);
    isConfirmingRemove.value = false;
    testResult.value = null;
    useAlert(t('CRM_AI.PROVIDER.REMOVED'));
    emit('updated', data);
  } catch (_) {
    useAlert(t('CRM_AI.PROVIDER.REMOVE_ERROR'));
  } finally {
    isRemoving.value = false;
  }
};
</script>

<template>
  <li
    class="flex flex-col gap-3 p-4 min-w-0"
    :data-testid="`ai-voice-${provider.id}`"
  >
    <div class="flex flex-wrap items-center justify-between gap-2 min-w-0">
      <div class="flex flex-wrap items-center gap-2 min-w-0">
        <h4 class="text-heading-3 text-n-slate-12 mb-0 break-words">
          {{ name }}
        </h4>
      </div>
      <label
        v-if="hasKey"
        class="flex items-center gap-2 text-body-main text-n-slate-12"
      >
        <Switch
          :model-value="provider.enabled"
          :disabled="isToggling"
          :aria-label="`${t('CRM_AI.WEB_SEARCH.KEY.ON')}: ${name}`"
          data-testid="ai-voice-enabled"
          @update:model-value="toggle"
        />
        {{
          provider.enabled
            ? t('CRM_AI.WEB_SEARCH.KEY.ON')
            : t('CRM_AI.WEB_SEARCH.KEY.OFF')
        }}
      </label>
      <NextButton
        v-else-if="!isEditing"
        type="button"
        data-testid="ai-voice-add"
        :label="t('CRM_AI.PROVIDER.ADD')"
        :aria-label="`${t('CRM_AI.PROVIDER.ADD')}: ${name}`"
        :disabled="encryptionMissing"
        sm
        @click="startEditing"
      />
    </div>

    <p
      v-if="everywhere"
      class="text-body-main text-n-slate-11 mb-0 break-words"
      data-testid="ai-voice-unlocks"
    >
      {{ t('CRM_AI.OPENROUTER.UNLOCKS') }}
    </p>

    <p
      v-if="priceText"
      class="text-label-small text-n-slate-11 mb-0 break-words"
      data-testid="ai-voice-price"
    >
      {{ priceText }}
    </p>

    <div
      v-if="hasKey"
      class="flex flex-col gap-0.5 min-w-0"
      data-testid="ai-voice-saved-key"
    >
      <span class="text-body-main text-n-slate-12 break-words">
        {{ t('CRM_AI.PROVIDER.SAVED_KEY', { hint: provider.key_hint }) }}
      </span>
      <span v-if="keyDate" class="text-label-small text-n-slate-11 break-words">
        {{ t('CRM_AI.PROVIDER.SAVED_KEY_DATE', { date: keyDate }) }}
      </span>
      <span
        v-if="everywhere"
        class="text-label-small text-n-slate-11 break-words"
        data-testid="ai-voice-used-by"
      >
        {{
          usedBy
            ? t('CRM_AI.PROVIDER.USED_BY', { names: usedBy })
            : t('CRM_AI.PROVIDER.NOT_USED')
        }}
      </span>
    </div>

    <p
      v-if="everywhere && hasKey && !provider.enabled"
      class="rounded-xl bg-n-amber-3 text-n-amber-11 px-4 py-3 text-body-main mb-0 break-words"
      data-testid="ai-voice-off"
    >
      {{ t('CRM_AI.OPENROUTER.OFF') }}
    </p>

    <form
      v-if="isEditing"
      class="flex flex-col gap-4"
      data-testid="ai-voice-form"
      novalidate
      @submit.prevent="save"
    >
      <div class="flex flex-col gap-1 min-w-0">
        <Input
          v-model="form.apiKey"
          type="password"
          autocomplete="off"
          spellcheck="false"
          data-testid="ai-voice-key"
          :label="t('CRM_AI.PROVIDER.API_KEY')"
          :placeholder="t('CRM_AI.VOICE.KEY.PLACEHOLDER', { provider: name })"
          :disabled="encryptionMissing"
        />
        <p
          v-if="whereText"
          class="text-label-small text-n-slate-11 mb-0 break-words"
          data-testid="ai-voice-key-where"
        >
          {{ whereText }}
        </p>
        <p class="text-label-small text-n-slate-11 mb-0 break-words">
          {{ t('CRM_AI.PROVIDER.API_KEY_HELP') }}
        </p>
      </div>
      <p
        v-if="saveError"
        role="alert"
        class="rounded-xl bg-n-ruby-3 text-n-ruby-11 px-4 py-3 text-body-main mb-0 break-words"
        data-testid="ai-voice-error"
      >
        {{ saveError }}
      </p>
      <div class="flex flex-wrap gap-2">
        <NextButton
          type="submit"
          data-testid="ai-voice-save"
          :label="t('CRM_AI.PROVIDER.SAVE')"
          sm
          :is-loading="isSaving"
          :disabled="isSaving"
        />
        <NextButton
          type="button"
          data-testid="ai-voice-test"
          :label="t('CRM_AI.PROVIDER.TEST')"
          :aria-label="`${t('CRM_AI.PROVIDER.TEST')}: ${name}`"
          slate
          faded
          sm
          :is-loading="isTesting"
          :disabled="isTesting"
          @click="testConnection"
        />
        <NextButton
          type="button"
          data-testid="ai-voice-cancel"
          :label="t('CRM_AI.PROVIDER.CANCEL')"
          slate
          faded
          sm
          @click="stopEditing"
        />
      </div>
    </form>

    <div
      v-else-if="isConfirmingRemove"
      class="flex flex-col gap-2 rounded-xl bg-n-alpha-1 px-3 py-2"
      data-testid="ai-voice-confirm-remove"
    >
      <p class="text-body-main text-n-slate-12 mb-0 break-words">
        {{ removeText }}
      </p>
      <div class="flex flex-wrap gap-2">
        <NextButton
          type="button"
          data-testid="ai-voice-remove-yes"
          :label="t('CRM_AI.PROVIDER.CONFIRM_REMOVE_YES')"
          ruby
          sm
          :is-loading="isRemoving"
          :disabled="isRemoving"
          @click="removeKey"
        />
        <NextButton
          type="button"
          data-testid="ai-voice-remove-no"
          :label="t('CRM_AI.PROVIDER.CANCEL')"
          slate
          faded
          sm
          @click="isConfirmingRemove = false"
        />
      </div>
    </div>

    <div v-else-if="hasKey" class="flex flex-wrap items-center gap-2">
      <NextButton
        type="button"
        data-testid="ai-voice-test"
        :label="t('CRM_AI.PROVIDER.TEST')"
        :aria-label="`${t('CRM_AI.PROVIDER.TEST')}: ${name}`"
        slate
        faded
        sm
        :is-loading="isTesting"
        :disabled="isTesting"
        @click="testConnection"
      />
      <NextButton
        type="button"
        data-testid="ai-voice-replace"
        :label="t('CRM_AI.PROVIDER.REPLACE')"
        :aria-label="`${t('CRM_AI.PROVIDER.REPLACE')}: ${name}`"
        slate
        faded
        sm
        @click="startEditing"
      />
      <NextButton
        type="button"
        data-testid="ai-voice-remove"
        :label="t('CRM_AI.PROVIDER.REMOVE')"
        :aria-label="`${t('CRM_AI.PROVIDER.REMOVE')}: ${name}`"
        ruby
        faded
        sm
        @click="isConfirmingRemove = true"
      />
    </div>

    <p
      v-if="testResult"
      role="status"
      class="text-body-main mb-0 break-words"
      :class="testResult.ok ? 'text-n-teal-11' : 'text-n-ruby-11'"
      data-testid="ai-voice-test-result"
    >
      {{ testResult.text }}
    </p>
  </li>
</template>
