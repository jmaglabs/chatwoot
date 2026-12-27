<script setup>
import { computed, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmAiAPI from 'dashboard/api/crmAi';
import Input from 'dashboard/components-next/input/Input.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import { aiErrorLabel } from './helpers';
import { useAccountKey } from './useAccountKey';

// One key of the account of an AI provider, which can have several
// (ProviderKeys.vue). The key is write-only: once saved only its last characters
// come back. The confirmation to remove it names who uses it and says whether
// they stop or go on with another key.
const props = defineProps({
  // One item of provider_status.providers of the CRM AI settings endpoint.
  provider: { type: Object, required: true },
  // One of provider.keys, when it has several (useAccountKey).
  // eslint-disable-next-line vue/no-unused-properties -- read by useAccountKey
  savedKey: { type: Object, default: null },
  // The form of one more key of a provider that has one.
  isNew: { type: Boolean, default: false },
  // The main AI of the account: { chain, usedBy, ready }.
  accountAi: { type: Object, default: null },
  encryptionMissing: { type: Boolean, default: false },
});
const emit = defineEmits(['updated', 'cancel']);
const { t } = useI18n();

const isEditing = ref(props.isNew);
const isConfirmingRemove = ref(false);
const isSaving = ref(false);
const isTesting = ref(false);
const isRemoving = ref(false);
const saveError = ref('');
const testResult = ref(null);
const form = reactive({ apiKey: '', baseUrl: '', name: '' });

const choosers = computed(() => {
  const names = (props.provider.agents || []).map(agent => agent.name);
  if (props.provider.agentless) names.push(t('CRM_AI.AGENTLESS.TITLE'));
  return names;
});
const {
  chainUses,
  hasKey,
  isCovered,
  keyDate,
  keyId,
  name,
  refusedText,
  shown,
  title,
  usedBy,
} = useAccountKey(props, choosers);

const addressChanged = computed(
  () => form.baseUrl.trim() !== (shown.value.api_base_url || '')
);

const startEditing = () => {
  form.apiKey = '';
  form.baseUrl = shown.value.api_base_url || '';
  form.name = shown.value.name || '';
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
  if (props.isNew) emit('cancel');
};

const removeText = computed(() => {
  if (!usedBy.value) {
    return t('CRM_AI.PROVIDER.CONFIRM_REMOVE', { provider: name.value });
  }
  const values = { provider: name.value, names: usedBy.value };
  return isCovered.value
    ? t('CRM_AI.KEYS.CONFIRM_REMOVE_COVERED', values)
    : t('CRM_AI.PROVIDER.CONFIRM_REMOVE_USED', values);
});

const save = async () => {
  if (isSaving.value) return;
  const apiKey = form.apiKey.trim();
  saveError.value = '';
  if (!apiKey && !hasKey.value) {
    saveError.value = t('CRM_AI.PROVIDER.NEED_KEY');
    return;
  }
  isSaving.value = true;
  try {
    const values = {
      name: form.name.trim() || null,
      api_base_url: form.baseUrl.trim() || null,
      ...(apiKey && { api_key: apiKey }),
    };
    const { data } = props.isNew
      ? await CrmAiAPI.createKey({ provider: props.provider.id, ...values })
      : await CrmAiAPI.saveKey(keyId.value, values);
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
    const { data } = await CrmAiAPI.testConnection(keyId.value);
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
    const { data } = await CrmAiAPI.removeKey(keyId.value);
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
    class="flex flex-col gap-3 p-4"
    :data-testid="`ai-provider-${provider.id}`"
  >
    <div class="flex flex-wrap items-center justify-between gap-2">
      <h4 class="text-heading-3 text-n-slate-12 mb-0 min-w-0 break-words">
        {{ isNew ? t('CRM_AI.KEYS.ANOTHER', { provider: name }) : title }}
      </h4>
      <NextButton
        v-if="!hasKey && !isEditing"
        type="button"
        data-testid="ai-provider-add"
        :label="t('CRM_AI.PROVIDER.ADD')"
        :aria-label="`${t('CRM_AI.PROVIDER.ADD')}: ${name}`"
        :disabled="encryptionMissing"
        sm
        @click="startEditing"
      />
    </div>

    <p
      v-if="!hasKey && usedBy"
      role="status"
      class="rounded-xl bg-n-amber-3 text-n-amber-11 px-4 py-3 text-body-main mb-0 break-words"
      data-testid="ai-provider-stopped"
    >
      {{
        accountAi?.ready
          ? t('CRM_AI.KEYS.WITHOUT_KEY_MAIN', { names: usedBy })
          : t('CRM_AI.PROVIDER.WITHOUT_KEY_USED', { names: usedBy })
      }}
    </p>

    <div
      v-if="hasKey"
      class="flex flex-col gap-0.5 min-w-0"
      data-testid="ai-provider-saved-key"
    >
      <span class="text-body-main text-n-slate-12 break-words">
        {{ t('CRM_AI.PROVIDER.SAVED_KEY', { hint: shown.key_hint }) }}
      </span>
      <span v-if="keyDate" class="text-label-small text-n-slate-11 break-words">
        {{ t('CRM_AI.PROVIDER.SAVED_KEY_DATE', { date: keyDate }) }}
      </span>
      <span
        v-if="shown.api_base_url"
        class="text-label-small text-n-slate-11 break-all"
        data-testid="ai-provider-address"
      >
        {{ t('CRM_AI.PROVIDER.ADDRESS', { url: shown.api_base_url }) }}
      </span>
      <span
        class="text-label-small text-n-slate-11 break-words"
        data-testid="ai-provider-used-by"
      >
        {{
          usedBy
            ? t('CRM_AI.PROVIDER.USED_BY', { names: usedBy })
            : t('CRM_AI.PROVIDER.NOT_USED')
        }}
      </span>
    </div>

    <p
      v-if="hasKey && refusedText && !testResult?.ok"
      role="status"
      class="rounded-xl bg-n-amber-3 text-n-amber-11 px-4 py-3 text-body-main mb-0 break-words"
      data-testid="ai-provider-refused"
    >
      {{ refusedText }}
    </p>

    <form
      v-if="isEditing"
      class="flex flex-col gap-4"
      data-testid="ai-provider-form"
      novalidate
      @submit.prevent="save"
    >
      <div class="flex flex-col gap-1 min-w-0">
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
          {{ t('CRM_AI.PROVIDER.API_KEY_HELP') }}
          <template v-if="hasKey">
            {{ t('CRM_AI.PROVIDER.API_KEY_KEEP_HELP') }}
          </template>
        </p>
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
        <p
          v-if="addressChanged && usedBy"
          role="status"
          class="text-label-small text-n-amber-11 mb-0 break-words"
          data-testid="ai-provider-address-changed"
        >
          {{ t('CRM_AI.PROVIDER.ADDRESS_CHANGED', { names: usedBy }) }}
        </p>
      </div>
      <div class="flex flex-col gap-1 min-w-0">
        <Input
          v-model="form.name"
          type="text"
          autocomplete="off"
          maxlength="60"
          data-testid="ai-provider-name"
          :label="t('CRM_AI.KEYS.NAME')"
          :placeholder="t('CRM_AI.KEYS.NAME_PLACEHOLDER')"
        />
        <p class="text-label-small text-n-slate-11 mb-0 break-words">
          {{ t('CRM_AI.KEYS.NAME_HELP') }}
        </p>
      </div>
      <p
        v-if="saveError"
        role="alert"
        class="rounded-xl bg-n-ruby-3 text-n-ruby-11 px-4 py-3 text-body-main mb-0 break-words"
        data-testid="ai-provider-error"
      >
        {{ saveError }}
      </p>
      <div class="flex flex-wrap gap-2">
        <NextButton
          type="submit"
          data-testid="ai-provider-save"
          :label="t('CRM_AI.PROVIDER.SAVE')"
          sm
          :is-loading="isSaving"
          :disabled="isSaving"
        />
        <NextButton
          type="button"
          data-testid="ai-provider-cancel"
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
      data-testid="ai-provider-confirm-remove"
    >
      <p class="text-body-main text-n-slate-12 mb-0 break-words">
        {{ removeText }}
      </p>
      <p
        v-if="chainUses.length"
        class="text-body-main text-n-slate-12 mb-0 break-words"
        data-testid="ai-provider-leaves-list"
      >
        {{ t('CRM_AI.KEYS.LEAVES_LIST') }}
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
          @click="isConfirmingRemove = false"
        />
      </div>
    </div>

    <template v-else-if="hasKey">
      <div class="flex flex-wrap items-center gap-2">
        <NextButton
          type="button"
          data-testid="ai-provider-test"
          :label="t('CRM_AI.PROVIDER.TEST')"
          :aria-label="`${t('CRM_AI.PROVIDER.TEST')}: ${title}`"
          slate
          faded
          sm
          :is-loading="isTesting"
          :disabled="isTesting"
          @click="testConnection"
        />
        <NextButton
          type="button"
          data-testid="ai-provider-replace"
          :label="t('CRM_AI.PROVIDER.REPLACE')"
          :aria-label="`${t('CRM_AI.PROVIDER.REPLACE')}: ${title}`"
          slate
          faded
          sm
          @click="startEditing"
        />
        <NextButton
          type="button"
          data-testid="ai-provider-remove"
          :label="t('CRM_AI.PROVIDER.REMOVE')"
          :aria-label="`${t('CRM_AI.PROVIDER.REMOVE')}: ${title}`"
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
        data-testid="ai-provider-test-result"
      >
        {{ testResult.text }}
      </p>
    </template>
  </li>
</template>
