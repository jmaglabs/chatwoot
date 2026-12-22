<script setup>
import { computed, reactive, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmAiAPI from 'dashboard/api/crmAi';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import WebSearchKeyCard from './WebSearchKeyCard.vue';
import { useAccount } from 'dashboard/composables/useAccount';
import { providerName, WEB_SEARCH_KEYS_ELSEWHERE } from './helpers';

// Configurações da IA > Pesquisa na web: the account switch (off = no agent
// searches), what agents on "Usar padrão da conta" do, the limit per
// conversation and the main and reserve services, plus one card per service
// (Integrações de pesquisa na web). Each agent can still say yes or no. A
// service whose key has its own page (Serper.dev, in Integrações) stays a
// choice here, but its key is only linked, so it is managed in one place.
const props = defineProps({
  settings: { type: Object, required: true },
  // web_search of the CRM AI settings endpoint.
  webSearch: { type: Object, required: true },
  encryptionMissing: { type: Boolean, default: false },
});
const emit = defineEmits(['updated']);
const { t } = useI18n();
const { accountScopedRoute } = useAccount();

const FIELD_CLASS =
  'w-full !mb-0 px-3 py-2 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12 focus:outline-none focus:border-n-brand';

const form = reactive({
  allowed: true,
  byDefault: false,
  max: '5',
  provider: '',
  fallback: '',
});
const isSaving = ref(false);
const errorMessage = ref('');

watch(
  () => [
    props.settings.web_search_allowed,
    props.settings.web_search_default,
    props.settings.web_search_max_per_conversation,
    props.settings.web_search_provider,
    props.settings.web_search_fallback_provider,
  ],
  ([allowed, byDefault, max, provider, fallback]) => {
    Object.assign(form, {
      allowed: allowed !== false,
      byDefault: Boolean(byDefault),
      max: String(max ?? 5),
      provider: provider || '',
      fallback: fallback || '',
    });
    errorMessage.value = '';
  },
  { immediate: true }
);

const providers = computed(() => props.webSearch.providers || []);
const keyCards = computed(() =>
  providers.value.filter(item => !WEB_SEARCH_KEYS_ELSEWHERE[item.id])
);
const keysElsewhere = computed(() =>
  providers.value
    .filter(item => WEB_SEARCH_KEYS_ELSEWHERE[item.id])
    .map(item => ({ ...item, routeName: WEB_SEARCH_KEYS_ELSEWHERE[item.id] }))
);
const elsewhereState = item => {
  if (!item.key_present) return t('CRM_AI.WEB_SEARCH.ELSEWHERE.NO_KEY');
  return item.enabled
    ? t('CRM_AI.WEB_SEARCH.KEY.ON')
    : t('CRM_AI.WEB_SEARCH.KEY.OFF');
};
const maxLimit = computed(
  () => props.webSearch.max_per_conversation_limit || 50
);
const usable = computed(() =>
  providers.value.filter(item => item.key_present && item.enabled)
);
const options = list =>
  list.map(item => ({ value: item.id, label: providerName(item.id) }));
// A saved choice whose key was removed or turned off stays visible, marked.
const withSaved = (list, saved) => {
  if (!saved || list.some(item => item.value === saved)) return list;
  return [
    {
      value: saved,
      label: t('CRM_AI.WEB_SEARCH.PROVIDER_OFF', {
        provider: providerName(saved),
      }),
      disabled: true,
    },
    ...list,
  ];
};
const mainOptions = computed(() =>
  withSaved(options(usable.value), props.settings.web_search_provider)
);
const fallbackOptions = computed(() =>
  withSaved(
    options(usable.value.filter(item => item.id !== form.provider)),
    props.settings.web_search_fallback_provider
  )
);

const roleOf = id => {
  if (id === props.settings.web_search_provider) return 'main';
  if (id === props.settings.web_search_fallback_provider) return 'fallback';
  return '';
};
const roleLabel = id => {
  const role = roleOf(id);
  if (role === 'main') return t('CRM_AI.WEB_SEARCH.MAIN_TAG');
  if (role === 'fallback') return t('CRM_AI.WEB_SEARCH.FALLBACK_TAG');
  return '';
};

const status = computed(() => {
  if (!props.settings.web_search_allowed) return 'off';
  if (!usable.value.length) return 'no_key';
  return 'ready';
});

const setProvider = value => {
  form.provider = value;
  if (form.fallback === value) form.fallback = '';
};

const maxValue = computed(() => Number(form.max));

const save = async () => {
  if (isSaving.value) return;
  errorMessage.value = '';
  if (
    !Number.isInteger(maxValue.value) ||
    maxValue.value < 1 ||
    maxValue.value > maxLimit.value
  ) {
    errorMessage.value = t('CRM_AI.WEB_SEARCH.MAX_INVALID', {
      max: maxLimit.value,
    });
    return;
  }
  isSaving.value = true;
  try {
    const { data } = await CrmAiAPI.updateSettings({
      web_search_allowed: form.allowed,
      web_search_default: form.byDefault,
      web_search_max_per_conversation: maxValue.value,
      web_search_provider: form.provider || null,
      web_search_fallback_provider: form.fallback || null,
    });
    useAlert(t('CRM_AI.WEB_SEARCH.SAVED'));
    emit('updated', data);
  } catch (error) {
    errorMessage.value =
      error?.response?.data?.message || t('CRM_AI.SAVE_ERROR');
  } finally {
    isSaving.value = false;
  }
};
</script>

<template>
  <section
    class="flex flex-col rounded-xl outline outline-1 -outline-offset-1 outline-n-weak min-w-0"
    data-testid="ai-web-search"
  >
    <form
      class="flex flex-col gap-4 p-4 min-w-0"
      novalidate
      data-testid="ai-web-search-settings"
      @submit.prevent="save"
    >
      <div class="flex flex-col gap-1 min-w-0">
        <h3 class="text-heading-3 text-n-slate-12 mb-0 break-words">
          {{ t('CRM_AI.WEB_SEARCH.TITLE') }}
        </h3>
        <p class="text-label-small text-n-slate-11 mb-0 break-words">
          {{ t('CRM_AI.WEB_SEARCH.DESCRIPTION') }}
        </p>
      </div>

      <p
        role="status"
        class="rounded-xl px-4 py-3 text-body-main mb-0 break-words"
        :class="
          status === 'ready'
            ? 'bg-n-teal-3 text-n-teal-11'
            : 'bg-n-amber-3 text-n-amber-11'
        "
        :data-status="status"
        data-testid="ai-web-search-status"
      >
        <template v-if="status === 'off'">
          {{ t('CRM_AI.WEB_SEARCH.STATUS_OFF') }}
        </template>
        <template v-else-if="status === 'no_key'">
          {{ t('CRM_AI.WEB_SEARCH.STATUS_NO_KEY') }}
        </template>
        <template v-else>
          {{
            t('CRM_AI.WEB_SEARCH.STATUS_READY', {
              providers: usable.map(item => providerName(item.id)).join(', '),
            })
          }}
        </template>
      </p>

      <label class="flex items-start gap-3 min-w-0 cursor-pointer">
        <Switch
          v-model="form.allowed"
          class="mt-1"
          :aria-label="t('CRM_AI.WEB_SEARCH.ALLOWED')"
          data-testid="ai-web-search-allowed"
        />
        <span class="flex flex-col gap-0.5 min-w-0">
          <span class="text-body-main text-n-slate-12 break-words">
            {{ t('CRM_AI.WEB_SEARCH.ALLOWED') }}
          </span>
          <span class="text-label-small text-n-slate-11 break-words">
            {{ t('CRM_AI.WEB_SEARCH.ALLOWED_HELP') }}
          </span>
        </span>
      </label>

      <template v-if="form.allowed">
        <label class="flex items-start gap-3 min-w-0 cursor-pointer">
          <Switch
            v-model="form.byDefault"
            class="mt-1"
            :aria-label="t('CRM_AI.WEB_SEARCH.DEFAULT')"
            data-testid="ai-web-search-default"
          />
          <span class="flex flex-col gap-0.5 min-w-0">
            <span class="text-body-main text-n-slate-12 break-words">
              {{ t('CRM_AI.WEB_SEARCH.DEFAULT') }}
            </span>
            <span class="text-label-small text-n-slate-11 break-words">
              {{ t('CRM_AI.WEB_SEARCH.DEFAULT_HELP') }}
            </span>
          </span>
        </label>

        <div class="grid gap-4 sm:grid-cols-2">
          <label class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12">
            {{ t('CRM_AI.WEB_SEARCH.MAIN') }}
            <select
              :value="form.provider"
              data-testid="ai-web-search-main"
              class="ltr:pr-6 rtl:pl-6"
              :class="FIELD_CLASS"
              @change="setProvider($event.target.value)"
            >
              <option value="">{{ t('CRM_AI.WEB_SEARCH.FIRST_ON') }}</option>
              <option
                v-for="option in mainOptions"
                :key="option.value"
                :value="option.value"
                :disabled="option.disabled"
              >
                {{ option.label }}
              </option>
            </select>
          </label>
          <label class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12">
            {{ t('CRM_AI.WEB_SEARCH.FALLBACK') }}
            <select
              v-model="form.fallback"
              data-testid="ai-web-search-fallback"
              class="ltr:pr-6 rtl:pl-6"
              :class="FIELD_CLASS"
            >
              <option value="">{{ t('CRM_AI.WEB_SEARCH.NO_FALLBACK') }}</option>
              <option
                v-for="option in fallbackOptions"
                :key="option.value"
                :value="option.value"
                :disabled="option.disabled"
              >
                {{ option.label }}
              </option>
            </select>
          </label>
          <p class="mb-0 text-xs break-words sm:col-span-2 text-n-slate-11">
            {{ t('CRM_AI.WEB_SEARCH.ORDER_HELP') }}
          </p>
          <label class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12">
            {{ t('CRM_AI.WEB_SEARCH.MAX') }}
            <input
              v-model="form.max"
              type="number"
              inputmode="numeric"
              min="1"
              :max="maxLimit"
              step="1"
              data-testid="ai-web-search-max"
              :class="FIELD_CLASS"
            />
          </label>
        </div>
      </template>

      <p
        v-if="errorMessage"
        role="alert"
        class="rounded-xl bg-n-ruby-3 text-n-ruby-11 px-4 py-3 text-body-main mb-0 break-words"
        data-testid="ai-web-search-settings-error"
      >
        {{ errorMessage }}
      </p>
      <div>
        <NextButton
          type="submit"
          data-testid="ai-web-search-save-settings"
          :label="t('CRM_AI.WEB_SEARCH.SAVE')"
          sm
          :is-loading="isSaving"
          :disabled="isSaving"
        />
      </div>
    </form>

    <div class="flex flex-col gap-1 px-4 pt-4 border-t border-n-weak min-w-0">
      <h3 class="text-heading-3 text-n-slate-12 mb-0 break-words">
        {{ t('CRM_AI.WEB_SEARCH.KEYS_TITLE') }}
      </h3>
      <p class="text-label-small text-n-slate-11 mb-0 break-words">
        {{ t('CRM_AI.WEB_SEARCH.KEYS_DESCRIPTION') }}
      </p>
    </div>
    <ul
      class="flex flex-col m-0 list-none divide-y divide-n-weak"
      data-testid="ai-web-search-keys"
    >
      <WebSearchKeyCard
        v-for="provider in keyCards"
        :key="provider.id"
        :provider="provider"
        :role="roleOf(provider.id)"
        :encryption-missing="encryptionMissing"
        @updated="data => emit('updated', data)"
      />
      <li
        v-for="item in keysElsewhere"
        :key="item.id"
        class="flex flex-col gap-2 p-4 min-w-0"
        :data-testid="`ai-web-search-elsewhere-${item.id}`"
      >
        <div class="flex flex-wrap items-center justify-between gap-2 min-w-0">
          <div class="flex flex-wrap items-center gap-2 min-w-0">
            <h4 class="text-heading-3 text-n-slate-12 mb-0 break-words">
              {{ providerName(item.id) }}
            </h4>
            <span
              v-if="roleLabel(item.id)"
              class="inline-flex rounded-md px-2 py-0.5 text-label-small bg-n-brand/10 text-n-blue-11 whitespace-nowrap"
              data-testid="ai-web-search-role"
            >
              {{ roleLabel(item.id) }}
            </span>
          </div>
          <span
            class="text-body-main text-n-slate-12 break-words"
            data-testid="ai-web-search-elsewhere-state"
          >
            {{ elsewhereState(item) }}
          </span>
        </div>
        <p class="text-label-small text-n-slate-11 mb-0 break-words">
          {{ t('CRM_AI.WEB_SEARCH.ELSEWHERE.TEXT') }}
          <router-link
            :to="accountScopedRoute(item.routeName)"
            class="font-medium underline"
            data-testid="ai-web-search-elsewhere-link"
          >
            {{
              t('CRM_AI.WEB_SEARCH.ELSEWHERE.LINK', {
                provider: providerName(item.id),
              })
            }}
          </router-link>
        </p>
      </li>
    </ul>
  </section>
</template>
