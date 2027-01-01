<script setup>
import { computed, nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import CrmAiToolsAPI from 'dashboard/api/crmAiTools';
import Button from 'dashboard/components-next/button/Button.vue';
import { apiErrorMessage } from '../helpers';
import { testArguments } from '../tools';
import { pendingMarker } from '../integrationCatalog';

// The "Testar" button: one real call to the other system with what is on the
// screen, saved or not, and example values. No AI takes part and nothing is
// saved. A saved tool uses its stored secret when the field is blank.
const props = defineProps({
  toolId: { type: [Number, String], default: null },
  // What buildTool gives for the form.
  tool: { type: Object, required: true },
  fieldClass: { type: String, required: true },
});
const { t } = useI18n();

const values = ref({});
const result = ref(null);
const resultBox = ref(null);
const isTesting = ref(false);
const errorMessage = ref('');

const parameters = computed(() => props.tool.parameters || []);
const changesData = computed(() => props.tool.http_method !== 'GET');
// A part of a ready integration still to be changed (e.g. TABLE-NAME): calling
// it would only test an address that does not exist.
const marker = computed(() => pendingMarker(props.tool));
const statusText = status =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CRM_AI_TOOLS.STATUSES.${status.toUpperCase()}`);

const test = async () => {
  if (isTesting.value || marker.value) return;
  isTesting.value = true;
  errorMessage.value = '';
  result.value = null;
  try {
    const { data } = await CrmAiToolsAPI.test({
      ...props.tool,
      ...(props.toolId ? { id: props.toolId } : {}),
      arguments: testArguments(parameters.value, values.value),
    });
    result.value = data.payload;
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
  <section
    data-testid="ai-tool-test"
    class="flex flex-col gap-3 p-4 border rounded-xl border-n-weak"
  >
    <div class="flex flex-col gap-1">
      <h2 class="mb-0 text-sm font-medium text-n-slate-12">
        {{ t('CRM_AI_TOOLS.TEST.TITLE') }}
      </h2>
      <p class="mb-0 text-xs text-n-slate-11">
        {{ t('CRM_AI_TOOLS.TEST.HELP') }}
      </p>
    </div>
    <p
      v-if="changesData"
      role="status"
      data-testid="ai-tool-test-warning"
      class="px-3 py-2 mb-0 text-sm break-words rounded-lg bg-n-amber-3 text-n-amber-12"
    >
      {{ t('CRM_AI_TOOLS.TEST.ACTION_WARNING') }}
    </p>
    <div v-if="parameters.length" class="grid gap-3 sm:grid-cols-2">
      <label
        v-for="item in parameters"
        :key="item.name"
        class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12"
      >
        <span class="break-words">
          {{ item.name }}
          <span class="text-xs text-n-slate-11">
            {{ t('CRM_AI_TOOLS.TEST.VALUE') }}
          </span>
        </span>
        <input
          v-model="values[item.name]"
          data-testid="ai-tool-test-value"
          type="text"
          :class="fieldClass"
        />
      </label>
    </div>
    <div class="flex flex-col items-start gap-2">
      <p
        v-if="marker"
        role="status"
        data-testid="ai-tool-test-marker"
        class="mb-0 text-sm break-words text-n-amber-11"
      >
        {{ t('CRM_AI_CATALOG.CHANGE_MARKER', { marker }) }}
      </p>
      <Button
        data-testid="ai-tool-test-run"
        :label="t('CRM_AI_TOOLS.TEST.RUN')"
        icon="i-lucide-play"
        variant="faded"
        size="sm"
        type="button"
        :is-loading="isTesting"
        :disabled="isTesting || Boolean(marker)"
        @click="test"
      />
    </div>
    <p
      v-if="errorMessage"
      role="alert"
      data-testid="ai-tool-test-error"
      class="mb-0 text-sm break-words text-n-ruby-11"
    >
      {{ errorMessage }}
    </p>
    <div
      v-if="result"
      ref="resultBox"
      data-testid="ai-tool-test-result"
      class="flex flex-col gap-2 p-3 rounded-lg bg-n-alpha-1"
    >
      <p
        class="flex items-center gap-2 mb-0 text-sm font-medium break-words"
        :class="result.ok ? 'text-n-teal-11' : 'text-n-ruby-11'"
      >
        <span
          class="shrink-0"
          :class="result.ok ? 'i-lucide-circle-check' : 'i-lucide-circle-alert'"
          aria-hidden="true"
        />
        {{ statusText(result.status) }}
      </p>
      <p
        v-if="result.http_status || result.latency_ms"
        class="flex flex-wrap mb-0 text-xs gap-x-3 text-n-slate-11"
      >
        <span v-if="result.http_status">
          {{ t('CRM_AI_TOOLS.TEST.HTTP_STATUS', { code: result.http_status }) }}
        </span>
        <span
          v-if="result.latency_ms !== null && result.latency_ms !== undefined"
        >
          {{ t('CRM_AI_TOOLS.TEST.LATENCY', { ms: result.latency_ms }) }}
        </span>
      </p>
      <p
        v-if="result.missing?.length"
        data-testid="ai-tool-test-missing"
        class="mb-0 text-sm break-words text-n-slate-12"
      >
        {{
          t('CRM_AI_TOOLS.TEST.MISSING', { names: result.missing.join(', ') })
        }}
      </p>
      <template v-if="result.status !== 'missing_arguments'">
        <span class="text-xs font-medium text-n-slate-11">
          {{ t('CRM_AI_TOOLS.TEST.PREVIEW') }}
        </span>
        <div
          v-if="result.preview"
          data-testid="ai-tool-test-preview"
          class="p-2 overflow-auto font-mono text-xs [overflow-wrap:anywhere] whitespace-pre-wrap rounded max-h-64 bg-n-alpha-black2 text-n-slate-12"
        >
          {{ result.preview }}
        </div>
        <p v-else class="mb-0 text-sm text-n-slate-11">
          {{ t('CRM_AI_TOOLS.TEST.EMPTY_BODY') }}
        </p>
      </template>
    </div>
  </section>
</template>
