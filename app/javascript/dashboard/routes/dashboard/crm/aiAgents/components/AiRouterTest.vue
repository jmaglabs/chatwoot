<script setup>
import { computed, nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import CrmAiRoutersAPI from 'dashboard/api/crmAiRouters';
import Button from 'dashboard/components-next/button/Button.vue';
import { aiErrorLabel, formatUsd } from '../../../settings/crmAi/helpers';
import { apiErrorMessage } from '../helpers';
import { ROUTER_LIMITS } from '../routers';

// Sorts one made-up sentence with what is on the screen, saved or not. Nothing
// is sent to a customer, but the server asks the AI for real.
const props = defineProps({
  routerId: { type: [Number, String], default: null },
  config: { type: Object, required: true },
  fieldClass: { type: String, default: '' },
});
const { t, locale } = useI18n();

const text = ref('');
const result = ref(null);
const resultBox = ref(null);
const isTesting = ref(false);
const errorMessage = ref('');

const REASONS = {
  chosen: values => t('CRM_AI_ROUTERS.TEST.CHOSEN', values),
  low_confidence: values => t('CRM_AI_ROUTERS.TEST.LOW_CONFIDENCE', values),
  no_intent: () => t('CRM_AI_ROUTERS.TEST.NO_INTENT'),
  agent_off: values => t('CRM_AI_ROUTERS.TEST.AGENT_OFF', values),
  failed: values => t('CRM_AI_ROUTERS.TEST.FAILED', values),
};
const reasonText = computed(() =>
  REASONS[result.value.reason]({
    intent: result.value.intent,
    confidence: result.value.confidence,
    min: result.value.min_confidence,
    error: aiErrorLabel(t, result.value.error),
  })
);
const usageText = computed(() =>
  t('CRM_AI_AGENTS.TEST.USAGE', {
    model: result.value.model,
    input: result.value.input_tokens,
    output: result.value.output_tokens,
    cost: formatUsd(result.value.cost_cents, locale.value),
    seconds: new Intl.NumberFormat(locale.value.replace('_', '-'), {
      maximumFractionDigits: 1,
    }).format((result.value.latency_ms || 0) / 1000),
  })
);

const test = async () => {
  const message = text.value.trim();
  if (!message || isTesting.value) return;
  isTesting.value = true;
  errorMessage.value = '';
  result.value = null;
  try {
    const { data } = await CrmAiRoutersAPI.test({
      ...props.config,
      ...(props.routerId ? { id: props.routerId } : {}),
      message,
    });
    result.value = data.payload;
    // The bar with the save button would cover it.
    await nextTick();
    resultBox.value?.scrollIntoView?.({ block: 'center' });
  } catch (error) {
    errorMessage.value = apiErrorMessage(
      error,
      t('CRM_AI_AGENTS.GENERIC_ERROR')
    );
  } finally {
    isTesting.value = false;
  }
};
</script>

<template>
  <form
    data-testid="ai-router-test"
    class="flex flex-col gap-3 p-4 border rounded-xl border-n-weak"
    novalidate
    @submit.prevent="test"
  >
    <div class="flex flex-col gap-1">
      <label
        for="ai-router-test-text"
        class="mb-0 text-sm font-medium text-n-slate-12"
      >
        {{ t('CRM_AI_ROUTERS.TEST.TITLE') }}
      </label>
      <p class="mb-0 text-xs text-n-slate-11">
        {{ t('CRM_AI_ROUTERS.TEST.NOTICE') }}
      </p>
    </div>
    <div class="flex flex-col gap-2 sm:flex-row">
      <input
        id="ai-router-test-text"
        v-model="text"
        data-testid="ai-router-test-text"
        type="text"
        autocomplete="off"
        :maxlength="ROUTER_LIMITS.TEST_MESSAGE"
        :placeholder="t('CRM_AI_ROUTERS.TEST.PLACEHOLDER')"
        class="!mb-0"
        :class="fieldClass"
      />
      <Button
        data-testid="ai-router-test-send"
        :label="t('CRM_AI_ROUTERS.TEST.SEND')"
        type="submit"
        size="sm"
        variant="faded"
        class="self-start sm:self-center shrink-0"
        :is-loading="isTesting"
        :disabled="isTesting || !text.trim()"
      />
    </div>
    <p
      v-if="errorMessage"
      role="alert"
      data-testid="ai-router-test-error"
      class="mb-0 text-sm break-words text-n-ruby-11"
    >
      {{ errorMessage }}
    </p>
    <div
      v-if="result"
      ref="resultBox"
      role="status"
      data-testid="ai-router-test-result"
      class="flex flex-col gap-1 px-4 py-3 text-sm break-words rounded-xl bg-n-slate-3 text-n-slate-12"
    >
      <p class="mb-0">{{ reasonText }}</p>
      <p class="mb-0 font-medium">
        {{
          result.agent_name
            ? t('CRM_AI_ROUTERS.TEST.WHO', { name: result.agent_name })
            : t('CRM_AI_ROUTERS.TEST.NOBODY')
        }}
      </p>
      <p v-if="result.stage_name" class="mb-0">
        {{ t('CRM_AI_ROUTERS.TEST.STAGE', { stage: result.stage_name }) }}
      </p>
      <p v-if="result.model" class="mb-0 text-xs text-n-slate-11">
        {{ usageText }}
      </p>
    </div>
  </form>
</template>
