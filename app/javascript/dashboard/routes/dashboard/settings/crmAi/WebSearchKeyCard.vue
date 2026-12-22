<script setup>
import { computed, reactive, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmAiAPI from 'dashboard/api/crmAi';
import Input from 'dashboard/components-next/input/Input.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import { localeTag, providerName, webSearchErrorLabel } from './helpers';

// The account's key of one web search service (Tavily, Firecrawl...). The key is
// write-only: once saved only its last 4 characters come back. Turned off, the
// key stays saved and no agent uses it. "Testar conexão" works with the key
// typed (before saving) or with the saved one. With a key, the card shows the
// searches of this month and an optional monthly limit: at the limit no agent
// uses the service until the next month (Serper: also the Prospector).
const props = defineProps({
  // One item of web_search.providers of the CRM AI settings endpoint.
  provider: { type: Object, required: true },
  encryptionMissing: { type: Boolean, default: false },
  // Main or reserve of the account (a short tag on the card).
  role: { type: String, default: '' },
  // On the Serper.dev page of Integrations the note does not point to itself.
  onIntegrationsPage: { type: Boolean, default: false },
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
const limitForm = reactive({ value: props.provider.monthly_limit ?? '' });
const isSavingLimit = ref(false);
const limitError = ref('');
watch(
  () => props.provider.monthly_limit,
  value => {
    limitForm.value = value ?? '';
  }
);

const name = computed(() => providerName(props.provider.id));
const hasKey = computed(() => Boolean(props.provider.key_present));

const keyDate = computed(() => {
  const date = new Date(props.provider.key_updated_at || NaN);
  if (Number.isNaN(date.getTime())) return '';
  return new Intl.DateTimeFormat(localeTag(locale.value), {
    dateStyle: 'short',
  }).format(date);
});

const searches = computed(() => props.provider.searches_this_month || 0);
const monthlyLimit = computed(() => props.provider.monthly_limit || null);
const usageText = computed(() =>
  monthlyLimit.value
    ? t('CRM_AI.WEB_SEARCH.KEY.USAGE_OF', {
        count: searches.value,
        limit: monthlyLimit.value,
      })
    : t('CRM_AI.WEB_SEARCH.KEY.USAGE', { count: searches.value })
);
const limitReached = computed(
  () => Boolean(monthlyLimit.value) && searches.value >= monthlyLimit.value
);

const roleLabel = computed(() => {
  if (props.role === 'main') return t('CRM_AI.WEB_SEARCH.MAIN_TAG');
  if (props.role === 'fallback') return t('CRM_AI.WEB_SEARCH.FALLBACK_TAG');
  return '';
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
    const { data } = await CrmAiAPI.saveWebSearchKey(props.provider.id, {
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
    const { data } = await CrmAiAPI.testWebSearchConnection(
      props.provider.id,
      typed
    );
    testResult.value = data?.ok
      ? { ok: true, text: t('CRM_AI.PROVIDER.TEST_OK') }
      : {
          ok: false,
          text: t('CRM_AI.PROVIDER.TEST_FAILED', {
            reason: webSearchErrorLabel(t, data?.error_code),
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
    const { data } = await CrmAiAPI.saveWebSearchKey(props.provider.id, {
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

// Blank = no limit. A whole number from 1 to 1 000 000 (the API checks it again).
const saveLimit = async () => {
  if (isSavingLimit.value) return;
  const typed = String(limitForm.value ?? '').trim();
  const value = typed === '' ? null : Number(typed);
  limitError.value = '';
  if (value !== null && (!Number.isInteger(value) || value < 1)) {
    limitError.value = t('CRM_AI.WEB_SEARCH.KEY.LIMIT_INVALID');
    return;
  }
  isSavingLimit.value = true;
  try {
    const { data } = await CrmAiAPI.saveWebSearchKey(props.provider.id, {
      monthly_limit: value ?? '',
    });
    useAlert(t('CRM_AI.WEB_SEARCH.KEY.LIMIT_SAVED'));
    emit('updated', data);
  } catch (error) {
    limitError.value = error?.response?.data?.message || t('CRM_AI.SAVE_ERROR');
  } finally {
    isSavingLimit.value = false;
  }
};

const removeKey = async () => {
  if (isRemoving.value) return;
  isRemoving.value = true;
  try {
    const { data } = await CrmAiAPI.removeWebSearchKey(props.provider.id);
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
    :data-testid="`ai-web-search-${provider.id}`"
  >
    <div class="flex flex-wrap items-center justify-between gap-2 min-w-0">
      <div class="flex flex-wrap items-center gap-2 min-w-0">
        <h4 class="text-heading-3 text-n-slate-12 mb-0 break-words">
          {{ name }}
        </h4>
        <span
          v-if="roleLabel"
          class="inline-flex rounded-md px-2 py-0.5 text-label-small bg-n-brand/10 text-n-blue-11 whitespace-nowrap"
          data-testid="ai-web-search-role"
        >
          {{ roleLabel }}
        </span>
      </div>
      <label
        v-if="hasKey"
        class="flex items-center gap-2 text-body-main text-n-slate-12"
      >
        <Switch
          :model-value="provider.enabled"
          :disabled="isToggling"
          :aria-label="`${t('CRM_AI.WEB_SEARCH.KEY.ON')}: ${name}`"
          data-testid="ai-web-search-enabled"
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
        data-testid="ai-web-search-add"
        :label="t('CRM_AI.PROVIDER.ADD')"
        :aria-label="`${t('CRM_AI.PROVIDER.ADD')}: ${name}`"
        :disabled="encryptionMissing"
        sm
        @click="startEditing"
      />
    </div>

    <p class="text-label-small text-n-slate-11 mb-0 break-words">
      {{
        provider.reads_pages
          ? t('CRM_AI.WEB_SEARCH.KEY.READS_PAGES')
          : t('CRM_AI.WEB_SEARCH.KEY.SEARCH_ONLY')
      }}
    </p>
    <p
      v-if="provider.id === 'serper'"
      class="text-label-small text-n-slate-11 mb-0 break-words"
      data-testid="ai-web-search-serper-note"
    >
      {{
        onIntegrationsPage
          ? t('CRM_AI.WEB_SEARCH.KEY.SERPER_NOTE_HERE')
          : t('CRM_AI.WEB_SEARCH.KEY.SERPER_NOTE')
      }}
    </p>

    <div
      v-if="hasKey"
      class="flex flex-col gap-0.5 min-w-0"
      data-testid="ai-web-search-saved-key"
    >
      <span class="text-body-main text-n-slate-12 break-words">
        {{ t('CRM_AI.PROVIDER.SAVED_KEY', { hint: provider.key_hint }) }}
      </span>
      <span v-if="keyDate" class="text-label-small text-n-slate-11 break-words">
        {{ t('CRM_AI.PROVIDER.SAVED_KEY_DATE', { date: keyDate }) }}
      </span>
    </div>

    <form
      v-if="hasKey && !isEditing"
      class="flex flex-col gap-1.5 min-w-0"
      data-testid="ai-web-search-limit"
      novalidate
      @submit.prevent="saveLimit"
    >
      <p
        class="text-body-main mb-0 break-words"
        :class="limitReached ? 'text-n-amber-11' : 'text-n-slate-12'"
        data-testid="ai-web-search-usage"
      >
        {{ usageText }}
        <template v-if="limitReached">
          · {{ t('CRM_AI.WEB_SEARCH.KEY.LIMIT_REACHED') }}
        </template>
      </p>
      <div class="flex flex-wrap items-end gap-2 min-w-0">
        <Input
          v-model="limitForm.value"
          type="number"
          min="1"
          class="w-full max-w-[14rem]"
          data-testid="ai-web-search-limit-input"
          :label="t('CRM_AI.WEB_SEARCH.KEY.LIMIT')"
          :placeholder="t('CRM_AI.WEB_SEARCH.KEY.LIMIT_PLACEHOLDER')"
        />
        <NextButton
          type="submit"
          data-testid="ai-web-search-limit-save"
          :label="t('CRM_AI.WEB_SEARCH.KEY.LIMIT_SAVE')"
          :aria-label="`${t('CRM_AI.WEB_SEARCH.KEY.LIMIT_SAVE')}: ${name}`"
          slate
          faded
          sm
          :is-loading="isSavingLimit"
          :disabled="isSavingLimit"
        />
      </div>
      <p
        v-if="limitError"
        role="alert"
        class="text-label-small text-n-ruby-11 mb-0 break-words"
        data-testid="ai-web-search-limit-error"
      >
        {{ limitError }}
      </p>
    </form>

    <form
      v-if="isEditing"
      class="flex flex-col gap-4"
      data-testid="ai-web-search-form"
      novalidate
      @submit.prevent="save"
    >
      <div class="flex flex-col gap-1 min-w-0">
        <Input
          v-model="form.apiKey"
          type="password"
          autocomplete="off"
          spellcheck="false"
          data-testid="ai-web-search-key"
          :label="t('CRM_AI.PROVIDER.API_KEY')"
          :placeholder="
            t('CRM_AI.WEB_SEARCH.KEY.PLACEHOLDER', { provider: name })
          "
          :disabled="encryptionMissing"
        />
        <p class="text-label-small text-n-slate-11 mb-0 break-words">
          {{ t('CRM_AI.PROVIDER.API_KEY_HELP') }}
        </p>
      </div>
      <p
        v-if="saveError"
        role="alert"
        class="rounded-xl bg-n-ruby-3 text-n-ruby-11 px-4 py-3 text-body-main mb-0 break-words"
        data-testid="ai-web-search-error"
      >
        {{ saveError }}
      </p>
      <div class="flex flex-wrap gap-2">
        <NextButton
          type="submit"
          data-testid="ai-web-search-save"
          :label="t('CRM_AI.PROVIDER.SAVE')"
          sm
          :is-loading="isSaving"
          :disabled="isSaving"
        />
        <NextButton
          type="button"
          data-testid="ai-web-search-test"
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
          data-testid="ai-web-search-cancel"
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
      data-testid="ai-web-search-confirm-remove"
    >
      <p class="text-body-main text-n-slate-12 mb-0 break-words">
        {{ t('CRM_AI.WEB_SEARCH.KEY.CONFIRM_REMOVE', { provider: name }) }}
      </p>
      <div class="flex flex-wrap gap-2">
        <NextButton
          type="button"
          data-testid="ai-web-search-remove-yes"
          :label="t('CRM_AI.PROVIDER.CONFIRM_REMOVE_YES')"
          ruby
          sm
          :is-loading="isRemoving"
          :disabled="isRemoving"
          @click="removeKey"
        />
        <NextButton
          type="button"
          data-testid="ai-web-search-remove-no"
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
        data-testid="ai-web-search-test"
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
        data-testid="ai-web-search-replace"
        :label="t('CRM_AI.PROVIDER.REPLACE')"
        :aria-label="`${t('CRM_AI.PROVIDER.REPLACE')}: ${name}`"
        slate
        faded
        sm
        @click="startEditing"
      />
      <NextButton
        type="button"
        data-testid="ai-web-search-remove"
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
      data-testid="ai-web-search-test-result"
    >
      {{ testResult.text }}
    </p>
  </li>
</template>
