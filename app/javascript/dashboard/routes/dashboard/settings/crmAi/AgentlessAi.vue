<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { providerName, usableChain } from './helpers';

// Configurações da IA > Equipe de IA: the Equipe de IA and the features without
// an agent have no AI of their own to choose. They follow the main AI of the
// account and its reserves (AccountAiChain, in the tab Geral), shown here.
const props = defineProps({
  settings: { type: Object, required: true },
  // provider_status.providers of the CRM AI settings endpoint, each with its keys.
  providers: { type: Array, required: true },
});
const { t } = useI18n();
const route = useRoute();

const chain = computed(() =>
  usableChain(props.settings.ai_chain, props.providers).map(
    item => `${providerName(item.provider)} · ${item.model}`
  )
);
const main = computed(() => chain.value[0]);
const reserves = computed(() => chain.value.slice(1));
const generalTab = computed(() => ({
  path: route.path,
  query: { ...route.query, tab: 'general' },
}));
</script>

<template>
  <section
    class="flex flex-col gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4 min-w-0"
    data-testid="ai-agentless"
  >
    <div class="flex flex-col gap-1 min-w-0">
      <h3 class="text-heading-3 text-n-slate-12 mb-0 break-words">
        {{ t('CRM_AI.AGENTLESS.TITLE') }}
      </h3>
      <p class="text-label-small text-n-slate-11 mb-0 break-words">
        {{ t('CRM_AI.AGENTLESS.DESCRIPTION') }}
      </p>
    </div>

    <dl
      v-if="main"
      class="flex flex-col gap-3 rounded-lg bg-n-alpha-1 p-3 m-0 min-w-0"
    >
      <div class="flex flex-col gap-0.5 min-w-0">
        <dt class="text-label-small text-n-slate-11">
          {{ t('CRM_AI.AGENTLESS.MAIN') }}
        </dt>
        <dd
          class="text-body-main font-medium text-n-slate-12 m-0 break-words"
          data-testid="ai-agentless-main"
        >
          {{ main }}
        </dd>
      </div>
      <div class="flex flex-col gap-0.5 min-w-0">
        <dt class="text-label-small text-n-slate-11">
          {{ t('CRM_AI.AGENTLESS.RESERVES') }}
        </dt>
        <dd
          class="text-body-main text-n-slate-12 m-0 break-words"
          data-testid="ai-agentless-reserves"
        >
          <ol
            v-if="reserves.length"
            class="flex flex-col gap-0.5 m-0 list-none min-w-0"
          >
            <li v-for="(reserve, index) in reserves" :key="index">
              {{ `${index + 1}. ${reserve}` }}
            </li>
          </ol>
          <template v-else>{{ t('CRM_AI.AGENTLESS.NO_RESERVES') }}</template>
        </dd>
      </div>
    </dl>
    <p
      v-else
      role="status"
      class="rounded-xl bg-n-amber-3 text-n-amber-11 px-4 py-3 text-body-main mb-0 break-words"
      data-testid="ai-agentless-stopped"
    >
      {{
        settings.ai_chain?.length
          ? t('CRM_AI.AGENTLESS.OFF')
          : t('CRM_AI.AGENTLESS.EMPTY')
      }}
    </p>

    <RouterLink
      :to="generalTab"
      class="text-body-main font-medium text-n-blue-11 hover:underline break-words self-start"
      data-testid="ai-agentless-general"
    >
      {{ t('CRM_AI.AGENTLESS.OPEN_GENERAL') }}
    </RouterLink>

    <p class="text-label-small text-n-slate-11 mb-0 break-words">
      {{ t('CRM_AI.AGENTLESS.FEATURES') }}
    </p>
  </section>
</template>
