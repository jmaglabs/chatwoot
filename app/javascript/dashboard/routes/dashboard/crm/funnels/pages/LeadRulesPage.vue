<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmLeadRulesAPI from 'dashboard/api/crmLeadRules';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import {
  BaseTable,
  BaseTableCell,
  BaseTableRow,
} from 'dashboard/components-next/table';
import CrmEmptyState from '../../components/CrmEmptyState.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import { apiErrorMessage } from '../composables/useFunnelBoard';
import { useLeadRuleText } from '../composables/useLeadRuleText';
import { ROUTES } from '../helpers/constants';
import LeadTemperatureSettings from '../components/leadRules/LeadTemperatureSettings.vue';

// Lead rules of the account (administrators). Each one opens its own screen.
const { t } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();
const { conditionSummary } = useLeadRuleText();

const rules = ref([]);
const isLoading = ref(true);
const hasError = ref(false);
const savingId = ref(null);

const tableHeaders = computed(() => [
  t('CRM_LEADS.RULES.COLUMNS.NAME'),
  t('CRM_LEADS.RULES.COLUMNS.CONDITION'),
  t('CRM_LEADS.RULES.COLUMNS.CARD'),
  t('CRM_LEADS.RULES.COLUMNS.ACTIVE'),
]);

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmLeadRulesAPI.get();
    rules.value = data.payload || [];
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const cardText = rule =>
  rule.funnel_id
    ? t('CRM_LEADS.RULES.CARD', {
        funnel: rule.funnel_name,
        stage: rule.stage_name || t('CRM_LEADS.RULES.FIRST_STAGE'),
      })
    : t('CRM_LEADS.RULES.NO_CARD');

const toggleActive = async (rule, active) => {
  savingId.value = rule.id;
  try {
    const { data } = await CrmLeadRulesAPI.update(rule.id, { active });
    rules.value = rules.value.map(item => (item.id === data.id ? data : item));
    useAlert(
      active ? t('CRM_LEADS.RULES.TURNED_ON') : t('CRM_LEADS.RULES.TURNED_OFF')
    );
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_LEADS.RULES.GENERIC_ERROR')));
  } finally {
    savingId.value = null;
  }
};

onMounted(load);
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_LEADS.RULES.TITLE')"
    :description="t('CRM_LEADS.RULES.DESCRIPTION')"
    :back-url="accountScopedRoute(ROUTES.MANAGE)"
    :back-label="t('CRM_LEADS.RULES.BACK')"
  >
    <template #actions>
      <LeadTemperatureSettings />
      <Button
        :label="t('CRM_LEADS.RULES.CREATE')"
        icon="i-lucide-plus"
        size="sm"
        @click="router.push(accountScopedRoute(ROUTES.LEAD_RULE_NEW))"
      />
    </template>

    <Spinner v-if="isLoading" class="self-center my-10" />
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_LEADS.RULES.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_LEADS.RULES.RETRY')"
        size="sm"
        color="slate"
        variant="faded"
        @click="load"
      />
    </div>
    <CrmEmptyState
      v-else-if="!rules.length"
      icon="i-lucide-user-star"
      :title="t('CRM_LEADS.RULES.EMPTY')"
      :hint="t('CRM_LEADS.RULES.EMPTY_HINT')"
    />
    <template v-else>
      <BaseTable :headers="tableHeaders" :items="rules">
        <template #row="{ items }">
          <BaseTableRow v-for="rule in items" :key="rule.id" :item="rule">
            <BaseTableCell>
              <div class="flex flex-wrap items-center min-w-0 gap-2">
                <RouterLink
                  :to="
                    accountScopedRoute(ROUTES.LEAD_RULE, { ruleId: rule.id })
                  "
                  class="font-medium break-words text-n-slate-12 hover:underline"
                >
                  {{ rule.name }}
                </RouterLink>
                <span
                  v-if="rule.incomplete"
                  class="flex-shrink-0 px-2 py-0.5 text-xs font-medium rounded-md bg-n-amber-3 text-n-amber-11"
                >
                  {{ t('CRM_LEADS.RULES.INCOMPLETE') }}
                </span>
              </div>
            </BaseTableCell>
            <BaseTableCell>{{ conditionSummary(rule) }}</BaseTableCell>
            <BaseTableCell>{{ cardText(rule) }}</BaseTableCell>
            <BaseTableCell>
              <Switch
                :model-value="rule.active"
                :disabled="savingId === rule.id"
                :aria-label="
                  t('CRM_LEADS.RULES.TURN_ON_OFF', { name: rule.name })
                "
                @update:model-value="value => toggleActive(rule, value)"
              />
            </BaseTableCell>
          </BaseTableRow>
        </template>
      </BaseTable>
      <p class="mb-0 text-sm text-n-slate-11">
        {{ t('CRM_LEADS.RULES.ORDER_HINT') }}
      </p>
    </template>
  </CrmPageLayout>
</template>
