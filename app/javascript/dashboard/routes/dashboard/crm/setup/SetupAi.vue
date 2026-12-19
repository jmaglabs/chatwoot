<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmAiAPI from 'dashboard/api/crmAi';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import CrmAiProvider from 'dashboard/routes/dashboard/settings/crmAi/Provider.vue';
import {
  centsToInput,
  formatUsd,
  parseUsdToCents,
  providerName,
} from 'dashboard/routes/dashboard/settings/crmAi/helpers';

// Step 2: the provider keys (the same cards as Configurações › Inteligência
// artificial) and an optional monthly limit.
const emit = defineEmits(['changed']);
const { t, locale } = useI18n();

const readyProviders = ref([]);
const budgetCents = ref(null);
const threshold = ref(80);
const budgetInput = ref('');
const budgetError = ref('');
const isSaving = ref(false);
const loaded = ref(false);

const onProviderUpdated = data => {
  const settings = data?.settings || {};
  readyProviders.value = (data?.provider_status?.providers || [])
    .filter(provider => provider.key_present)
    .map(provider => provider.id);
  budgetCents.value = settings.monthly_budget_cents ?? null;
  threshold.value = Number(settings.alert_threshold_percent ?? 80);
  if (!loaded.value) {
    budgetInput.value = centsToInput(budgetCents.value, locale.value);
    loaded.value = true;
  }
  emit('changed');
};

const readyText = computed(() =>
  readyProviders.value.map(id => providerName(id)).join(', ')
);

const saveBudget = async () => {
  if (isSaving.value) return;
  budgetError.value = '';
  const cents = parseUsdToCents(budgetInput.value);
  if (Number.isNaN(cents) || cents === 0) {
    budgetError.value = t('CRM_AI.VALIDATION.BUDGET');
    return;
  }
  isSaving.value = true;
  try {
    const { data } = await CrmAiAPI.updateSettings({
      monthly_budget_cents: cents,
      alert_threshold_percent: threshold.value,
    });
    budgetCents.value = data?.settings?.monthly_budget_cents ?? cents;
    useAlert(t('CRM_SETUP.AI.BUDGET_SAVED'));
    emit('changed');
  } catch (error) {
    budgetError.value =
      error?.response?.data?.message || t('CRM_SETUP.SAVE_ERROR');
  } finally {
    isSaving.value = false;
  }
};
</script>

<template>
  <section class="flex flex-col gap-4" data-testid="setup-ai">
    <div class="flex flex-col gap-1 min-w-0">
      <h2 class="mb-0 text-heading-2 text-n-slate-12 break-words">
        {{ t('CRM_SETUP.AI.TITLE') }}
      </h2>
      <p class="mb-0 text-body-main text-n-slate-11 break-words">
        {{ t('CRM_SETUP.AI.HELP') }}
      </p>
    </div>

    <p
      v-if="readyProviders.length"
      class="flex items-start gap-2 px-4 py-3 mb-0 rounded-xl bg-n-teal-3 text-n-teal-11 text-body-main break-words"
      data-testid="setup-ai-ready"
    >
      <span class="flex-shrink-0 i-lucide-check size-4 mt-0.5" />
      <span class="min-w-0">
        {{ t('CRM_SETUP.AI.READY', { providers: readyText }) }}
      </span>
    </p>
    <p
      v-else-if="loaded"
      class="px-4 py-3 mb-0 rounded-xl bg-n-amber-3 text-n-amber-11 text-body-main break-words"
      data-testid="setup-ai-not-ready"
    >
      {{ t('CRM_SETUP.AI.NOT_READY') }}
    </p>

    <CrmAiProvider :show-agentless="false" @updated="onProviderUpdated" />

    <form
      v-if="loaded"
      class="flex flex-col gap-3 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
      data-testid="setup-budget"
      @submit.prevent="saveBudget"
    >
      <h3 class="mb-0 text-heading-3 text-n-slate-12 break-words">
        {{ t('CRM_SETUP.AI.BUDGET_TITLE') }}
      </h3>
      <p class="mb-0 text-body-main text-n-slate-11 break-words">
        {{ t('CRM_SETUP.AI.BUDGET_HELP') }}
      </p>
      <p
        class="mb-0 text-label-small text-n-slate-11 break-words"
        data-testid="setup-budget-current"
      >
        {{
          budgetCents
            ? t('CRM_SETUP.AI.BUDGET_CURRENT', {
                value: formatUsd(budgetCents, locale),
              })
            : t('CRM_SETUP.AI.BUDGET_NONE')
        }}
      </p>
      <div class="flex flex-wrap items-end gap-3">
        <div class="w-full min-w-0 sm:max-w-xs">
          <Input
            v-model="budgetInput"
            data-testid="setup-budget-input"
            inputmode="decimal"
            :label="t('CRM_SETUP.AI.BUDGET_LABEL')"
            :placeholder="t('CRM_SETUP.AI.BUDGET_PLACEHOLDER')"
          />
        </div>
        <Button
          data-testid="setup-budget-save"
          type="submit"
          :label="t('CRM_SETUP.AI.BUDGET_SAVE')"
          sm
          :is-loading="isSaving"
        />
      </div>
      <p
        v-if="budgetError"
        role="alert"
        class="mb-0 text-label-small text-n-ruby-11 break-words"
        data-testid="setup-budget-error"
      >
        {{ budgetError }}
      </p>
    </form>
  </section>
</template>
