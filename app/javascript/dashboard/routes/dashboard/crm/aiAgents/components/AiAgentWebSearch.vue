<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { providerName } from '../../../settings/crmAi/helpers';
import {
  AI_SETTINGS_ROUTE,
  WEB_SEARCH_CHOICES,
  webSearchState,
} from '../helpers';

// Whether this agent may look things up on the internet, and with which
// service. The keys and the account rules are in Configurações da IA.
const props = defineProps({
  // The CRM AI settings endpoint, or null while it loads.
  aiSettings: { type: Object, default: null },
  fieldClass: { type: String, default: '' },
});
const form = defineModel({ type: Object, required: true });

const { t } = useI18n();
const { accountScopedRoute } = useAccount();
// The AI settings stay with administrators: the roles with ai_agent_manage
// see the warning without the link.
const { isAdmin } = useAdmin();

const CHOICE_KEYS = { account: 'ACCOUNT', on: 'ON', off: 'OFF' };

const accountDefault = computed(() =>
  props.aiSettings?.settings?.web_search_default
    ? t('CRM_AI_AGENTS.WEB_SEARCH.DEFAULT_ON')
    : t('CRM_AI_AGENTS.WEB_SEARCH.DEFAULT_OFF')
);
const choiceLabel = choice =>
  choice === 'account' && props.aiSettings
    ? t('CRM_AI_AGENTS.WEB_SEARCH.CHOICES.ACCOUNT_NOW', {
        state: accountDefault.value,
      })
    : t(`CRM_AI_AGENTS.WEB_SEARCH.CHOICES.${CHOICE_KEYS[choice]}`);

const state = computed(() => webSearchState(form.value, props.aiSettings));

const services = computed(() => props.aiSettings?.web_search?.providers || []);
const usableServices = computed(() =>
  services.value.filter(item => item.key_present && item.enabled)
);
const accountService = computed(() => {
  const settings = props.aiSettings?.settings || {};
  const usable = usableServices.value.map(item => item.id);
  const chosen = settings.web_search_provider;
  return usable.includes(chosen) ? chosen : usable[0] || null;
});
// A saved choice that lost its key stays visible, marked, so nothing changes
// without the person seeing it.
const serviceOptions = computed(() => {
  const list = usableServices.value.map(item => ({
    value: item.id,
    label: providerName(item.id),
    disabled: false,
  }));
  const saved = form.value.web_search_provider;
  if (!saved || list.some(item => item.value === saved)) return list;
  return [
    {
      value: saved,
      label: t('CRM_AI_AGENTS.WEB_SEARCH.SERVICE_OFF', {
        provider: providerName(saved),
      }),
      disabled: true,
    },
    ...list,
  ];
});
const accountServiceLabel = computed(() =>
  accountService.value
    ? t('CRM_AI_AGENTS.WEB_SEARCH.SERVICE_ACCOUNT_NAMED', {
        provider: providerName(accountService.value),
      })
    : t('CRM_AI_AGENTS.WEB_SEARCH.SERVICE_ACCOUNT')
);
</script>

<template>
  <section class="flex flex-col gap-2" data-testid="ai-agent-web-search">
    <h2 class="mb-0 text-sm font-medium text-n-slate-12">
      {{ t('CRM_AI_AGENTS.WEB_SEARCH.TITLE') }}
    </h2>
    <p class="mb-0 text-xs text-n-slate-11">
      {{ t('CRM_AI_AGENTS.WEB_SEARCH.HELP') }}
    </p>
    <ul
      role="radiogroup"
      :aria-label="t('CRM_AI_AGENTS.WEB_SEARCH.TITLE')"
      class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
    >
      <li v-for="choice in WEB_SEARCH_CHOICES" :key="choice">
        <label
          :data-testid="`ai-agent-web-search-${choice}`"
          class="flex items-start gap-3 px-3 py-2 text-sm cursor-pointer text-n-slate-12"
        >
          <input
            v-model="form.web_search"
            type="radio"
            name="ai-agent-web-search"
            :value="choice"
            class="mt-0.5 shrink-0"
          />
          <span class="min-w-0 break-words">{{ choiceLabel(choice) }}</span>
        </label>
      </li>
    </ul>

    <label
      v-if="form.web_search !== 'off'"
      class="flex flex-col gap-1 text-sm text-n-slate-12"
    >
      {{ t('CRM_AI_AGENTS.WEB_SEARCH.SERVICE') }}
      <select
        v-model="form.web_search_provider"
        data-testid="ai-agent-web-search-provider"
        class="ltr:pr-6 rtl:pl-6"
        :class="fieldClass"
      >
        <option value="">{{ accountServiceLabel }}</option>
        <option
          v-for="option in serviceOptions"
          :key="option.value"
          :value="option.value"
          :disabled="option.disabled"
        >
          {{ option.label }}
        </option>
      </select>
    </label>

    <div
      v-if="state.problem"
      role="status"
      data-testid="ai-agent-web-search-problem"
      class="flex flex-col items-start gap-2 px-4 py-3 text-sm rounded-xl bg-n-amber-3 text-n-amber-12"
    >
      <p class="mb-0 break-words">
        {{
          state.problem === 'ACCOUNT_OFF'
            ? t('CRM_AI_AGENTS.WEB_SEARCH.ACCOUNT_OFF')
            : t('CRM_AI_AGENTS.WEB_SEARCH.NO_SERVICE')
        }}
      </p>
      <router-link
        v-if="isAdmin"
        data-testid="ai-agent-web-search-link"
        :to="accountScopedRoute(AI_SETTINGS_ROUTE, {}, { tab: 'web' })"
        class="font-medium underline text-n-amber-12"
      >
        {{ t('CRM_AI_AGENTS.WEB_SEARCH.LINK') }}
      </router-link>
    </div>
  </section>
</template>
