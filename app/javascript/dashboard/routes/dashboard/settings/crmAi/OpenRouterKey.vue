<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmAiAPI from 'dashboard/api/crmAi';
import Input from 'dashboard/components-next/input/Input.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { aiErrorLabel, localeTag } from './helpers';

// Optional OpenRouter key of the account, used by the conversation classifier
// and the Captain conditions of automations. Write-only like the provider key:
// once saved only its last characters come back, with Replace, Test and Remove.
// Without it those features stay off; nothing falls back to another key.
const { t, locale } = useI18n();

const isLoading = ref(true);
const loadFailed = ref(false);
const settings = ref({});
const apiKey = ref('');
const replacing = ref(false);
const isSaving = ref(false);
const saveError = ref('');
const confirmingRemove = ref(false);
const isRemoving = ref(false);
const isTesting = ref(false);
const testResult = ref(null);

const keyPresent = computed(() =>
  Boolean(settings.value.openrouter_api_key_present)
);
const showInput = computed(() => !keyPresent.value || replacing.value);
const encryptionMissing = computed(
  () => settings.value.encryption_available === false
);

const keyDate = computed(() => {
  const date = new Date(settings.value.openrouter_api_key_updated_at);
  if (Number.isNaN(date.getTime())) return '';
  return new Intl.DateTimeFormat(localeTag(locale.value), {
    dateStyle: 'short',
  }).format(date);
});

const apply = data => {
  settings.value = data?.settings || {};
  apiKey.value = '';
  replacing.value = false;
  confirmingRemove.value = false;
};

const load = async () => {
  isLoading.value = true;
  loadFailed.value = false;
  try {
    const { data } = await CrmAiAPI.getSettings();
    apply(data);
  } catch (_) {
    loadFailed.value = true;
  } finally {
    isLoading.value = false;
  }
};

const save = async () => {
  if (isSaving.value) return;
  saveError.value = '';
  const value = apiKey.value.trim();
  if (!value) {
    saveError.value = t('CRM_AI.OPENROUTER.NEED_KEY');
    return;
  }
  isSaving.value = true;
  try {
    const { data } = await CrmAiAPI.updateSettings({
      openrouter_api_key: value,
    });
    apply(data);
    testResult.value = null;
    useAlert(t('CRM_AI.OPENROUTER.SAVED'));
  } catch (error) {
    saveError.value = error?.response?.data?.message || t('CRM_AI.SAVE_ERROR');
  } finally {
    isSaving.value = false;
  }
};

const test = async () => {
  if (isTesting.value) return;
  isTesting.value = true;
  testResult.value = null;
  try {
    const { data } = await CrmAiAPI.testOpenRouter();
    testResult.value = data?.ok
      ? { ok: true, text: t('CRM_AI.OPENROUTER.TEST_OK') }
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

const remove = async () => {
  if (isRemoving.value) return;
  isRemoving.value = true;
  try {
    const { data } = await CrmAiAPI.removeOpenRouterKey();
    apply(data);
    testResult.value = null;
    useAlert(t('CRM_AI.OPENROUTER.REMOVED'));
  } catch (_) {
    useAlert(t('CRM_AI.OPENROUTER.REMOVE_ERROR'));
  } finally {
    isRemoving.value = false;
  }
};

const startReplace = () => {
  replacing.value = true;
  apiKey.value = '';
  saveError.value = '';
};

const cancelReplace = () => {
  replacing.value = false;
  apiKey.value = '';
  saveError.value = '';
};

onMounted(load);
</script>

<template>
  <section
    class="flex flex-col gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4"
    data-testid="ai-openrouter"
  >
    <div class="flex flex-col gap-1 min-w-0">
      <h3 class="text-heading-3 text-n-slate-12 mb-0 break-words">
        {{ t('CRM_AI.OPENROUTER.TITLE') }}
      </h3>
      <p class="text-label-small text-n-slate-11 mb-0 break-words">
        {{ t('CRM_AI.OPENROUTER.DESCRIPTION') }}
      </p>
    </div>

    <div
      v-if="isLoading"
      class="flex items-center gap-2 text-n-slate-11 text-body-main"
      data-testid="ai-openrouter-loading"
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
        data-testid="ai-openrouter-retry"
        :label="t('CRM_AI.RETRY')"
        slate
        faded
        sm
        @click="load"
      />
    </div>

    <form
      v-else-if="showInput"
      class="flex flex-col gap-2 min-w-0"
      data-testid="ai-openrouter-form"
      novalidate
      @submit.prevent="save"
    >
      <p
        v-if="!keyPresent"
        role="status"
        class="text-body-main text-n-slate-11 mb-0 break-words"
        data-testid="ai-openrouter-off"
      >
        {{ t('CRM_AI.OPENROUTER.OFF') }}
      </p>
      <Input
        v-model="apiKey"
        type="password"
        autocomplete="off"
        spellcheck="false"
        data-testid="ai-openrouter-key"
        :label="t('CRM_AI.OPENROUTER.API_KEY')"
        :placeholder="t('CRM_AI.OPENROUTER.API_KEY_PLACEHOLDER')"
        :disabled="encryptionMissing"
      />
      <p class="text-label-small text-n-slate-11 mb-0 break-words">
        {{ t('CRM_AI.PROVIDER.API_KEY_HELP') }}
      </p>
      <p
        v-if="saveError"
        role="alert"
        class="rounded-xl bg-n-ruby-3 text-n-ruby-11 px-4 py-3 text-body-main mb-0 break-words"
        data-testid="ai-openrouter-error"
      >
        {{ saveError }}
      </p>
      <div class="flex flex-wrap items-center gap-2">
        <NextButton
          type="submit"
          data-testid="ai-openrouter-save"
          :label="t('CRM_AI.OPENROUTER.SAVE')"
          sm
          :is-loading="isSaving"
          :disabled="isSaving || encryptionMissing"
        />
        <NextButton
          v-if="keyPresent"
          type="button"
          data-testid="ai-openrouter-cancel-replace"
          :label="t('CRM_AI.PROVIDER.CANCEL_REPLACE')"
          slate
          link
          sm
          @click="cancelReplace"
        />
      </div>
    </form>

    <div v-else class="flex flex-col gap-2 min-w-0">
      <span class="text-heading-3 text-n-slate-12">
        {{ t('CRM_AI.OPENROUTER.API_KEY') }}
      </span>
      <div
        class="flex flex-col gap-0.5 min-w-0"
        data-testid="ai-openrouter-saved-key"
      >
        <span class="text-body-main text-n-slate-12 break-words">
          {{
            t('CRM_AI.PROVIDER.SAVED_KEY', {
              hint: settings.openrouter_api_key_hint,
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
      <div v-if="!confirmingRemove" class="flex flex-wrap items-center gap-2">
        <NextButton
          type="button"
          data-testid="ai-openrouter-replace"
          :label="t('CRM_AI.PROVIDER.REPLACE')"
          slate
          faded
          sm
          @click="startReplace"
        />
        <NextButton
          type="button"
          data-testid="ai-openrouter-test"
          :label="t('CRM_AI.PROVIDER.TEST')"
          slate
          faded
          sm
          :is-loading="isTesting"
          :disabled="isTesting"
          @click="test"
        />
        <NextButton
          type="button"
          data-testid="ai-openrouter-remove"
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
        data-testid="ai-openrouter-confirm-remove"
      >
        <p class="text-body-main text-n-slate-12 mb-0 break-words">
          {{ t('CRM_AI.OPENROUTER.CONFIRM_REMOVE') }}
        </p>
        <div class="flex flex-wrap gap-2">
          <NextButton
            type="button"
            data-testid="ai-openrouter-remove-yes"
            :label="t('CRM_AI.PROVIDER.CONFIRM_REMOVE_YES')"
            ruby
            sm
            :is-loading="isRemoving"
            :disabled="isRemoving"
            @click="remove"
          />
          <NextButton
            type="button"
            data-testid="ai-openrouter-remove-no"
            :label="t('CRM_AI.PROVIDER.CANCEL')"
            slate
            faded
            sm
            @click="confirmingRemove = false"
          />
        </div>
      </div>
      <p
        v-if="testResult"
        role="status"
        class="text-body-main mb-0 break-words"
        :class="testResult.ok ? 'text-n-teal-11' : 'text-n-ruby-11'"
        data-testid="ai-openrouter-test-result"
      >
        {{ testResult.text }}
      </p>
    </div>
  </section>
</template>
