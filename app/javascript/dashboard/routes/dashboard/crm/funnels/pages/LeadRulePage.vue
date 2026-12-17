<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import CrmLeadRulesAPI from 'dashboard/api/crmLeadRules';
import CrmLeadSourcesAPI from 'dashboard/api/crmLeadSources';
import WhatsappFlowsAPI from 'dashboard/api/whatsappFlows';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import LeadRuleExistingContacts from '../components/leadRules/LeadRuleExistingContacts.vue';
import LeadRuleForm from '../components/leadRules/LeadRuleForm.vue';
import { apiErrorMessage } from '../composables/useFunnelBoard';
import { ROUTES } from '../helpers/constants';

// Create or edit one lead rule (administrators). Editing also offers to apply
// it to the contacts that were already here.
const { t } = useI18n();
const router = useRouter();
const store = useStore();
const { route, accountScopedRoute } = useAccount();

const inboxes = useMapGetter('inboxes/getInboxes');
const labels = useMapGetter('labels/getLabels');
const agents = useMapGetter('agents/getAgents');

const rule = ref(null);
const funnels = ref([]);
const leadSources = ref([]);
const whatsappFlows = ref([]);
const isLoading = ref(true);
const hasError = ref(false);
const isMissing = ref(false);
const isSaving = ref(false);
const saveError = ref('');
const formKey = ref(0);
const deleteDialog = ref(null);
const isDeleting = ref(false);
let loadCount = 0;

const isNew = computed(() => route.name === ROUTES.LEAD_RULE_NEW);
const ruleId = computed(() => Number(route.params.ruleId) || null);
// "Criar regra para esta fonte" opens a new rule with the source chosen.
const presetLeadSourceId = computed(() =>
  isNew.value ? Number(route.query?.lead_source_id) || null : null
);

const goToList = () => router.push(accountScopedRoute(ROUTES.LEAD_RULES));

const load = async () => {
  loadCount += 1;
  const current = loadCount;
  isLoading.value = true;
  hasError.value = false;
  isMissing.value = false;
  saveError.value = '';
  try {
    const [funnelsResponse, sourcesResponse, ruleResponse, flowsResponse] =
      await Promise.all([
        CrmFunnelsAPI.get(),
        CrmLeadSourcesAPI.get(),
        isNew.value ? null : CrmLeadRulesAPI.show(ruleId.value),
        // Optional list: without it the page still works for other conditions.
        Promise.resolve()
          .then(() => WhatsappFlowsAPI.getAll())
          .catch(() => null),
      ]);
    if (current !== loadCount) return;
    funnels.value = funnelsResponse.data.payload || [];
    leadSources.value = sourcesResponse.data.payload || [];
    whatsappFlows.value = flowsResponse?.data?.payload || [];
    rule.value = ruleResponse ? ruleResponse.data : null;
    formKey.value += 1;
  } catch (error) {
    if (current !== loadCount) return;
    rule.value = null;
    if (error?.response?.status === 404) isMissing.value = true;
    else hasError.value = true;
  } finally {
    if (current === loadCount) isLoading.value = false;
  }
};

const onSubmit = async payload => {
  isSaving.value = true;
  saveError.value = '';
  try {
    if (isNew.value) {
      const { data } = await CrmLeadRulesAPI.create(payload);
      useAlert(t('CRM_LEADS.RULE.CREATED'));
      router.push(accountScopedRoute(ROUTES.LEAD_RULE, { ruleId: data.id }));
    } else {
      const { data } = await CrmLeadRulesAPI.update(ruleId.value, payload);
      rule.value = data;
      useAlert(t('CRM_LEADS.RULE.SAVED'));
    }
  } catch (error) {
    saveError.value = apiErrorMessage(
      error,
      t('CRM_LEADS.RULES.GENERIC_ERROR')
    );
  } finally {
    isSaving.value = false;
  }
};

const confirmDelete = async () => {
  isDeleting.value = true;
  try {
    await CrmLeadRulesAPI.delete(ruleId.value);
    deleteDialog.value?.close();
    useAlert(t('CRM_LEADS.RULE.DELETED'));
    goToList();
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_LEADS.RULES.GENERIC_ERROR')));
  } finally {
    isDeleting.value = false;
  }
};

onMounted(() => {
  store.dispatch('labels/get');
  store.dispatch('agents/get');
});

watch(() => [route.name, ruleId.value], load, { immediate: true });
</script>

<template>
  <CrmPageLayout
    :title="
      isNew ? t('CRM_LEADS.RULE.NEW_TITLE') : t('CRM_LEADS.RULE.EDIT_TITLE')
    "
    :description="t('CRM_LEADS.RULE.DESCRIPTION')"
    :back-url="accountScopedRoute(ROUTES.LEAD_RULES)"
    :back-label="t('CRM_LEADS.RULE.BACK')"
  >
    <Spinner v-if="isLoading" class="self-center my-10" />
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_LEADS.RULE.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_LEADS.RULES.RETRY')"
        size="sm"
        color="slate"
        variant="faded"
        @click="load"
      />
    </div>
    <p
      v-else-if="isMissing"
      class="py-10 mb-0 text-sm text-center text-n-slate-11"
    >
      {{ t('CRM_LEADS.RULE.NOT_FOUND') }}
    </p>
    <template v-else>
      <p
        v-if="rule?.incomplete"
        role="alert"
        class="max-w-3xl px-4 py-3 mb-0 text-sm rounded-xl bg-n-amber-3 text-n-amber-11"
      >
        {{ t('CRM_LEADS.RULE.INCOMPLETE') }}
      </p>
      <LeadRuleForm
        :key="formKey"
        :rule="rule"
        :funnels="funnels"
        :inboxes="inboxes"
        :agents="agents"
        :labels="labels"
        :lead-sources="leadSources"
        :preset-lead-source-id="presetLeadSourceId"
        :whatsapp-flows="whatsappFlows"
        :is-saving="isSaving"
        :error="saveError"
        @submit="onSubmit"
        @cancel="goToList"
      />

      <template v-if="rule">
        <LeadRuleExistingContacts :rule="rule" />

        <section
          class="flex flex-col max-w-3xl gap-3 p-4 border rounded-xl border-n-weak"
          aria-labelledby="crm-lead-rule-delete-title"
        >
          <h2
            id="crm-lead-rule-delete-title"
            class="mb-0 text-sm font-medium text-n-slate-12"
          >
            {{ t('CRM_LEADS.DELETE.TITLE') }}
          </h2>
          <p class="mb-0 text-sm text-n-slate-11">
            {{ t('CRM_LEADS.DELETE.DESCRIPTION') }}
          </p>
          <div>
            <Button
              :label="t('CRM_LEADS.DELETE.CONFIRM')"
              icon="i-lucide-trash-2"
              size="sm"
              color="slate"
              variant="faded"
              @click="deleteDialog?.open()"
            />
          </div>
        </section>
      </template>
    </template>

    <Dialog
      ref="deleteDialog"
      type="alert"
      :title="t('CRM_LEADS.DELETE.DIALOG_TITLE', { name: rule?.name || '' })"
      :description="t('CRM_LEADS.DELETE.DESCRIPTION')"
      :confirm-button-label="t('CRM_LEADS.DELETE.CONFIRM')"
      :cancel-button-label="t('CRM_LEADS.RULE.CANCEL')"
      :is-loading="isDeleting"
      @confirm="confirmDelete"
    />
  </CrmPageLayout>
</template>
