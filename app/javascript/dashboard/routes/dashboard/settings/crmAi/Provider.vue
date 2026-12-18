<script setup>
import { computed, onMounted, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmAiAPI from 'dashboard/api/crmAi';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { aiErrorLabel, localeTag } from './helpers';

// Provider section of Settings > Inteligência artificial: the account brings its own provider
// key. The key is write-only: once saved only its last characters come back,
// with Replace, Test connection and Remove. Without a key no AI call is made.
const emit = defineEmits(['saved']);
const { t, locale } = useI18n();

const PROVIDER_NAMES = {
  openai: 'OpenAI',
  anthropic: 'Anthropic',
  gemini: 'Gemini',
};

const isLoading = ref(true);
const loadFailed = ref(false);
const isSaving = ref(false);
const saveError = ref('');
const settings = ref({});
const providerStatus = ref({ configured: false, providers: [] });
const replacingKey = ref(false);
const confirmingRemove = ref(false);
const isRemoving = ref(false);
const isTesting = ref(false);
const testResult = ref(null);

const form = reactive({ provider: '', apiKey: '', model: '', baseUrl: '' });

const keyPresent = computed(() => Boolean(settings.value.api_key_present));
// Provider of the saved key (an old key without a provider is OpenAI's).
const savedProvider = computed(
  () =>
    settings.value.provider ||
    (keyPresent.value ? providerStatus.value.effective_provider : '')
);

const applySettings = data => {
  settings.value = data?.settings || {};
  providerStatus.value = data?.provider_status || {
    configured: false,
    providers: [],
  };
  form.provider = savedProvider.value || '';
  form.model = settings.value.model || '';
  form.baseUrl = settings.value.api_base_url || '';
  form.apiKey = '';
  replacingKey.value = false;
  confirmingRemove.value = false;
};

const providerChanged = computed(
  () => keyPresent.value && form.provider !== savedProvider.value
);
const showKeyInput = computed(
  () => !keyPresent.value || replacingKey.value || providerChanged.value
);
const encryptionMissing = computed(
  () => settings.value.encryption_available === false
);

const providerOptions = computed(() =>
  (providerStatus.value.providers || []).map(provider => ({
    value: provider.id,
    label: PROVIDER_NAMES[provider.id] || provider.id,
  }))
);

const providerName = id => PROVIDER_NAMES[id] || id;

// Only an account with its own API address says the model here (the provider's
// default may not exist there). Each AI agent chooses its own in its form.
const hasOwnAddress = computed(() => Boolean(form.baseUrl.trim()));

// Agents that go back to the default model when this form is saved: their model
// is not offered by the new provider, or only existed at the removed address.
const resetAgents = computed(() => {
  const before =
    settings.value.provider || providerStatus.value.default_provider;
  const providerSwitched = Boolean(form.provider) && form.provider !== before;
  const addressRemoved =
    Boolean(settings.value.api_base_url) && !hasOwnAddress.value;
  if (!providerSwitched && !addressRemoved) return [];
  return (providerStatus.value.agents || []).filter(
    agent => agent.provider !== form.provider
  );
});
const resetWarning = computed(() => {
  if (!resetAgents.value.length) return '';
  const provider = (providerStatus.value.providers || []).find(
    item => item.id === form.provider
  );
  return t('CRM_AI.PROVIDER.AGENTS_RESET', {
    provider: providerName(form.provider),
    names: resetAgents.value.map(agent => agent.name).join(', '),
    model:
      (hasOwnAddress.value && form.model.trim()) ||
      provider?.default_model ||
      '',
  });
});

// A model only makes sense for its provider: reset it when the provider changes.
const setProvider = value => {
  if (value === form.provider) return;
  form.provider = value;
  form.model = '';
  testResult.value = null;
};

const validationError = computed(() => {
  if (!form.provider) return t('CRM_AI.PROVIDER.NEED_PROVIDER');
  if (showKeyInput.value && !form.apiKey.trim()) {
    return t('CRM_AI.PROVIDER.NEED_KEY');
  }
  return '';
});
const showValidation = ref(false);

const payload = () => {
  const data = {
    provider: form.provider,
    api_base_url: form.baseUrl.trim() || null,
  };
  if (hasOwnAddress.value) data.model = form.model.trim() || null;
  if (showKeyInput.value) data.api_key = form.apiKey.trim();
  return data;
};

const keyDate = computed(() => {
  const date = new Date(settings.value.api_key_updated_at);
  if (Number.isNaN(date.getTime())) return '';
  return new Intl.DateTimeFormat(localeTag(locale.value), {
    dateStyle: 'short',
  }).format(date);
});

const load = async () => {
  isLoading.value = true;
  loadFailed.value = false;
  try {
    const { data } = await CrmAiAPI.getSettings();
    applySettings(data);
  } catch (_) {
    loadFailed.value = true;
  } finally {
    isLoading.value = false;
  }
};

const save = async () => {
  if (isSaving.value) return;
  showValidation.value = true;
  saveError.value = '';
  if (validationError.value) return;
  isSaving.value = true;
  try {
    const { data } = await CrmAiAPI.updateSettings(payload());
    applySettings(data);
    showValidation.value = false;
    testResult.value = null;
    useAlert(t('CRM_AI.PROVIDER.SAVED'));
    emit('saved');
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
    const { data } = await CrmAiAPI.testConnection();
    testResult.value = data?.ok
      ? { ok: true, text: t('CRM_AI.PROVIDER.TEST_OK') }
      : {
          ok: false,
          text: t('CRM_AI.PROVIDER.TEST_FAILED', {
            reason: aiErrorLabel(t, data?.error_code),
          }),
        };
  } catch (_) {
    testResult.value = { ok: false, text: t('CRM_AI.PROVIDER.TEST_ERROR') };
  } finally {
    isTesting.value = false;
  }
};

const removeKey = async () => {
  if (isRemoving.value) return;
  isRemoving.value = true;
  try {
    const { data } = await CrmAiAPI.removeKey();
    applySettings(data);
    testResult.value = null;
    useAlert(t('CRM_AI.PROVIDER.REMOVED'));
    emit('saved');
  } catch (_) {
    useAlert(t('CRM_AI.PROVIDER.REMOVE_ERROR'));
  } finally {
    isRemoving.value = false;
  }
};

const startReplace = () => {
  replacingKey.value = true;
  form.apiKey = '';
};

const cancelReplace = () => {
  replacingKey.value = false;
  form.apiKey = '';
  form.provider = savedProvider.value || '';
  form.model = settings.value.model || '';
};

onMounted(load);
</script>

<template>
  <div data-testid="crm-ai-provider" class="flex flex-col gap-6">
    <div
      v-if="isLoading"
      class="flex items-center gap-2 text-n-slate-11 text-body-main"
      data-testid="ai-provider-loading"
    >
      <Spinner />
      {{ t('CRM_AI.LOADING') }}
    </div>

    <div
      v-else-if="loadFailed"
      role="alert"
      class="flex flex-wrap items-center justify-between gap-3 rounded-xl bg-n-ruby-3 text-n-ruby-11 px-4 py-3 text-body-main"
    >
      <span class="min-w-0 break-words">{{ t('CRM_AI.LOAD_ERROR') }}</span>
      <NextButton
        data-testid="ai-provider-retry"
        :label="t('CRM_AI.RETRY')"
        slate
        faded
        sm
        @click="load"
      />
    </div>

    <form
      v-else
      class="flex flex-col gap-4"
      data-testid="ai-provider-form"
      novalidate
      @submit.prevent="save"
    >
      <section
        class="flex flex-col gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4"
      >
        <div class="flex flex-col gap-1 min-w-0">
          <h3 class="text-heading-3 text-n-slate-12 mb-0 break-words">
            {{ t('CRM_AI.PROVIDER.TITLE') }}
          </h3>
          <p class="text-label-small text-n-slate-11 mb-0 break-words">
            {{ t('CRM_AI.PROVIDER.DESCRIPTION') }}
          </p>
        </div>

        <p
          v-if="providerStatus.configured"
          role="status"
          class="text-body-main text-n-slate-12 mb-0 break-words"
          data-testid="ai-provider-ready"
        >
          {{
            t('CRM_AI.PROVIDER.READY', {
              provider: providerName(providerStatus.effective_provider),
            })
          }}
        </p>
        <p
          v-else
          role="status"
          class="rounded-xl bg-n-amber-3 text-n-amber-11 px-4 py-3 text-body-main mb-0 break-words"
          data-testid="ai-provider-not-ready"
        >
          {{ t('CRM_AI.PROVIDER.NOT_READY') }}
        </p>

        <p
          v-if="encryptionMissing"
          role="alert"
          class="rounded-xl bg-n-amber-3 text-n-amber-11 px-4 py-3 text-body-main mb-0 break-words"
          data-testid="ai-provider-encryption"
        >
          {{ t('CRM_AI.PROVIDER.ENCRYPTION_MISSING') }}
        </p>

        <div class="flex flex-col gap-1 min-w-0">
          <span class="text-heading-3 text-n-slate-12">
            {{ t('CRM_AI.PROVIDER.PROVIDER') }}
          </span>
          <Select
            :model-value="form.provider"
            data-testid="ai-provider-select"
            :options="providerOptions"
            :placeholder="t('CRM_AI.PROVIDER.PROVIDER_PLACEHOLDER')"
            :aria-label="t('CRM_AI.PROVIDER.PROVIDER')"
            @update:model-value="setProvider"
          />
        </div>

        <div class="flex flex-col gap-2 min-w-0">
          <template v-if="showKeyInput">
            <Input
              v-model="form.apiKey"
              type="password"
              autocomplete="off"
              spellcheck="false"
              data-testid="ai-provider-key"
              :label="t('CRM_AI.PROVIDER.API_KEY')"
              :placeholder="t('CRM_AI.PROVIDER.API_KEY_PLACEHOLDER')"
              :disabled="encryptionMissing"
            />
            <p class="text-label-small text-n-slate-11 mb-0 break-words">
              {{
                providerChanged
                  ? t('CRM_AI.PROVIDER.API_KEY_NEW_PROVIDER')
                  : t('CRM_AI.PROVIDER.API_KEY_HELP')
              }}
            </p>
            <div v-if="keyPresent">
              <NextButton
                type="button"
                data-testid="ai-provider-cancel-replace"
                :label="t('CRM_AI.PROVIDER.CANCEL_REPLACE')"
                slate
                link
                sm
                @click="cancelReplace"
              />
            </div>
          </template>
          <template v-else>
            <span class="text-heading-3 text-n-slate-12">
              {{ t('CRM_AI.PROVIDER.API_KEY') }}
            </span>
            <div
              class="flex flex-col gap-0.5 min-w-0"
              data-testid="ai-provider-saved-key"
            >
              <span class="text-body-main text-n-slate-12 break-words">
                {{
                  t('CRM_AI.PROVIDER.SAVED_KEY', {
                    hint: settings.api_key_hint,
                  })
                }}
              </span>
              <span
                v-if="keyDate"
                class="text-label-small text-n-slate-11 break-words"
              >
                {{ t('CRM_AI.PROVIDER.SAVED_KEY_DATE', { date: keyDate }) }}
              </span>
            </div>
            <div
              v-if="!confirmingRemove"
              class="flex flex-wrap items-center gap-2"
            >
              <NextButton
                type="button"
                data-testid="ai-provider-replace"
                :label="t('CRM_AI.PROVIDER.REPLACE')"
                slate
                faded
                sm
                @click="startReplace"
              />
              <NextButton
                type="button"
                data-testid="ai-provider-test"
                :label="t('CRM_AI.PROVIDER.TEST')"
                slate
                faded
                sm
                :is-loading="isTesting"
                :disabled="isTesting"
                @click="testConnection"
              />
              <NextButton
                type="button"
                data-testid="ai-provider-remove"
                :label="t('CRM_AI.PROVIDER.REMOVE')"
                ruby
                faded
                sm
                @click="confirmingRemove = true"
              />
            </div>
            <div
              v-else
              class="flex flex-col gap-2 rounded-xl bg-n-alpha-1 px-3 py-2"
              data-testid="ai-provider-confirm-remove"
            >
              <p class="text-body-main text-n-slate-12 mb-0 break-words">
                {{ t('CRM_AI.PROVIDER.CONFIRM_REMOVE') }}
              </p>
              <div class="flex flex-wrap gap-2">
                <NextButton
                  type="button"
                  data-testid="ai-provider-remove-yes"
                  :label="t('CRM_AI.PROVIDER.CONFIRM_REMOVE_YES')"
                  ruby
                  sm
                  :is-loading="isRemoving"
                  :disabled="isRemoving"
                  @click="removeKey"
                />
                <NextButton
                  type="button"
                  data-testid="ai-provider-remove-no"
                  :label="t('CRM_AI.PROVIDER.CANCEL')"
                  slate
                  faded
                  sm
                  @click="confirmingRemove = false"
                />
              </div>
            </div>
            <p class="text-label-small text-n-slate-11 mb-0 break-words">
              {{ t('CRM_AI.PROVIDER.TEST_HELP') }}
            </p>
            <p
              v-if="testResult"
              role="status"
              class="text-body-main mb-0 break-words"
              :class="testResult.ok ? 'text-n-teal-11' : 'text-n-ruby-11'"
              data-testid="ai-provider-test-result"
            >
              {{ testResult.text }}
            </p>
          </template>
        </div>

        <div class="flex flex-col gap-1 min-w-0">
          <Input
            v-model="form.baseUrl"
            type="url"
            inputmode="url"
            autocomplete="off"
            spellcheck="false"
            data-testid="ai-provider-base-url"
            :label="t('CRM_AI.PROVIDER.BASE_URL')"
            :placeholder="t('CRM_AI.PROVIDER.BASE_URL_PLACEHOLDER')"
          />
          <p class="text-label-small text-n-slate-11 mb-0 break-words">
            {{ t('CRM_AI.PROVIDER.BASE_URL_HELP') }}
          </p>
        </div>

        <div v-if="hasOwnAddress" class="flex flex-col gap-1 min-w-0">
          <Input
            v-model="form.model"
            autocomplete="off"
            spellcheck="false"
            data-testid="ai-provider-model"
            :label="t('CRM_AI.PROVIDER.ADDRESS_MODEL')"
          />
          <p class="text-label-small text-n-slate-11 mb-0 break-words">
            {{ t('CRM_AI.PROVIDER.ADDRESS_MODEL_HELP') }}
          </p>
        </div>
      </section>

      <div
        v-if="resetWarning"
        role="status"
        class="rounded-xl bg-n-amber-3 text-n-amber-11 px-4 py-3 text-body-main break-words"
        data-testid="ai-provider-agents-reset"
      >
        {{ resetWarning }}
      </div>

      <div
        v-if="(showValidation && validationError) || saveError"
        role="alert"
        class="rounded-xl bg-n-ruby-3 text-n-ruby-11 px-4 py-3 text-body-main break-words"
        data-testid="ai-provider-error"
      >
        {{ saveError || validationError }}
      </div>
      <div>
        <NextButton
          type="submit"
          data-testid="ai-provider-save"
          :label="t('CRM_AI.PROVIDER.SAVE')"
          :is-loading="isSaving"
          :disabled="isSaving"
        />
      </div>
    </form>
  </div>
</template>
