<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import { ROUTES } from '../../helpers/constants';

// Lead rules that act on a lead source. Funnel, stage, inbox and assignee are
// chosen in the rules; without a switched-on rule the lead becomes a contact
// marked as lead, but no card.
const props = defineProps({
  source: { type: Object, required: true },
});

const { t } = useI18n();
const { accountScopedRoute } = useAccount();

const rules = computed(() => props.source.rules || []);
const hasActiveRule = computed(() => rules.value.some(rule => rule.active));

const convertedRule = computed(() => {
  const id = props.source.converted_rule_id;
  if (!id) return null;
  return rules.value.find(rule => rule.id === id) || { id, name: '' };
});

const ruleRoute = rule =>
  accountScopedRoute(ROUTES.LEAD_RULE, { ruleId: rule.id });

const newRuleRoute = computed(() =>
  accountScopedRoute(
    ROUTES.LEAD_RULE_NEW,
    {},
    { lead_source_id: props.source.id }
  )
);

const ruleDetail = rule => {
  const parts = [];
  if (rule.any_lead_source) parts.push(t('CRM_LEAD_SOURCES.RULES.ANY_SOURCE'));
  parts.push(rule.funnel_name || t('CRM_LEAD_SOURCES.RULES.NO_FUNNEL'));
  return parts.join(' · ');
};
</script>

<template>
  <section
    class="flex flex-col gap-3 p-4 border rounded-xl border-n-weak"
    aria-labelledby="crm-lead-source-rules-title"
  >
    <h2
      id="crm-lead-source-rules-title"
      class="text-sm font-medium text-n-slate-12 mb-0"
    >
      {{ t('CRM_LEAD_SOURCES.RULES.TITLE') }}
    </h2>
    <p class="text-sm text-n-slate-11 mb-0">
      {{ t('CRM_LEAD_SOURCES.RULES.DESCRIPTION') }}
    </p>

    <p
      v-if="convertedRule"
      class="flex flex-wrap items-baseline gap-x-1 px-3 py-2 text-sm rounded-lg bg-n-alpha-2 text-n-slate-12 mb-0"
      data-notice="converted"
    >
      <span>{{ t('CRM_LEAD_SOURCES.RULES.CONVERTED') }}</span>
      <RouterLink
        :to="ruleRoute(convertedRule)"
        class="font-medium underline break-words text-n-blue-11"
      >
        {{ convertedRule.name || t('CRM_LEAD_SOURCES.RULES.OPEN_RULE') }}
      </RouterLink>
    </p>

    <p
      v-if="!hasActiveRule"
      role="status"
      class="flex items-start gap-2 px-3 py-2 text-sm rounded-lg bg-n-amber-3 text-n-amber-11 mb-0"
      data-notice="no-rule"
    >
      <Icon
        icon="i-lucide-triangle-alert"
        class="flex-shrink-0 mt-0.5 size-4"
      />
      <span>{{ t('CRM_LEAD_SOURCES.RULES.NO_RULE') }}</span>
    </p>

    <ul
      v-if="rules.length"
      class="flex flex-col p-0 m-0 list-none border divide-y rounded-lg border-n-weak divide-n-weak"
    >
      <li v-for="rule in rules" :key="rule.id">
        <RouterLink
          :to="ruleRoute(rule)"
          class="flex items-center gap-3 px-3 py-2 group"
        >
          <span class="flex flex-col flex-1 min-w-0 gap-0.5">
            <span
              class="text-sm font-medium break-words text-n-slate-12 group-hover:underline"
            >
              {{ rule.name }}
            </span>
            <span class="text-xs break-words text-n-slate-11">
              {{ ruleDetail(rule) }}
            </span>
          </span>
          <span
            class="flex-shrink-0 px-2 py-0.5 text-xs font-medium rounded-md"
            :class="
              rule.active
                ? 'bg-n-teal-3 text-n-teal-11'
                : 'bg-n-alpha-2 text-n-slate-11'
            "
            :data-active="rule.active"
          >
            {{
              rule.active
                ? t('CRM_LEAD_SOURCES.LIST.ACTIVE')
                : t('CRM_LEAD_SOURCES.LIST.INACTIVE')
            }}
          </span>
        </RouterLink>
      </li>
    </ul>

    <div>
      <RouterLink
        :to="newRuleRoute"
        class="inline-flex items-center gap-1.5 text-sm font-medium text-n-blue-11 hover:underline"
        data-action="new-rule"
      >
        <Icon icon="i-lucide-plus" class="flex-shrink-0 size-4" />
        {{ t('CRM_LEAD_SOURCES.RULES.CREATE') }}
      </RouterLink>
    </div>
  </section>
</template>
