<script setup>
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import { PARAMETER_TYPES, TOOL_LIMITS, emptyParameter } from '../tools';

// The data the AI takes from the conversation to call the other system. Each one
// goes in the address or the body with {{name}}, or else in the query (GET) or
// in a JSON with its name.
defineProps({
  fieldClass: { type: String, required: true },
});
const parameters = defineModel({ type: Array, required: true });

const { t } = useI18n();

const add = () => {
  if (parameters.value.length >= TOOL_LIMITS.PARAMETERS) return;
  parameters.value = [...parameters.value, emptyParameter()];
};
const remove = key => {
  parameters.value = parameters.value.filter(item => item.key !== key);
};
// Names are lowercase with _, the way the server wants them.
const setName = (item, value) => {
  item.name = value.toLowerCase().replace(/[^a-z0-9_]/g, '_');
};
</script>

<template>
  <section class="flex flex-col gap-3" data-testid="ai-tool-parameters">
    <div class="flex flex-col gap-1">
      <h2 class="mb-0 text-sm font-medium text-n-slate-12">
        {{ t('CRM_AI_TOOLS.PARAMETERS.TITLE') }}
      </h2>
      <p class="mb-0 text-xs text-n-slate-11">
        {{ t('CRM_AI_TOOLS.PARAMETERS.HELP') }}
      </p>
    </div>
    <p v-if="!parameters.length" class="mb-0 text-sm text-n-slate-11">
      {{ t('CRM_AI_TOOLS.PARAMETERS.EMPTY') }}
    </p>
    <ul v-else class="flex flex-col gap-3 m-0 list-none">
      <li
        v-for="item in parameters"
        :key="item.key"
        data-testid="ai-tool-parameter"
        class="flex flex-col gap-3 p-3 border rounded-xl border-n-weak"
      >
        <div class="grid gap-3 sm:grid-cols-2">
          <label class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12">
            {{ t('CRM_AI_TOOLS.PARAMETERS.NAME') }}
            <input
              :value="item.name"
              data-testid="ai-tool-parameter-name"
              type="text"
              maxlength="40"
              autocapitalize="off"
              spellcheck="false"
              :placeholder="t('CRM_AI_TOOLS.PARAMETERS.NAME_PLACEHOLDER')"
              :class="fieldClass"
              @input="setName(item, $event.target.value)"
            />
          </label>
          <label class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12">
            {{ t('CRM_AI_TOOLS.PARAMETERS.TYPE') }}
            <select
              v-model="item.type"
              data-testid="ai-tool-parameter-type"
              class="ltr:pr-6 rtl:pl-6"
              :class="fieldClass"
            >
              <option v-for="type in PARAMETER_TYPES" :key="type" :value="type">
                {{ t(`CRM_AI_TOOLS.PARAMETERS.TYPES.${type.toUpperCase()}`) }}
              </option>
            </select>
          </label>
        </div>
        <label class="flex flex-col gap-1 text-sm text-n-slate-12">
          {{ t('CRM_AI_TOOLS.PARAMETERS.DESCRIPTION') }}
          <input
            v-model="item.description"
            data-testid="ai-tool-parameter-description"
            type="text"
            :maxlength="TOOL_LIMITS.PARAMETER_DESCRIPTION"
            :placeholder="t('CRM_AI_TOOLS.PARAMETERS.DESCRIPTION_PLACEHOLDER')"
            :class="fieldClass"
          />
        </label>
        <div class="flex flex-wrap items-center justify-between gap-2">
          <label
            class="flex items-center gap-2 text-sm cursor-pointer text-n-slate-12"
          >
            <Checkbox
              v-model="item.required"
              data-testid="ai-tool-parameter-required"
            />
            {{ t('CRM_AI_TOOLS.PARAMETERS.REQUIRED') }}
          </label>
          <Button
            data-testid="ai-tool-parameter-remove"
            :aria-label="
              t('CRM_AI_TOOLS.PARAMETERS.REMOVE', { name: item.name || '' })
            "
            icon="i-lucide-trash-2"
            variant="ghost"
            color="slate"
            size="sm"
            type="button"
            @click="remove(item.key)"
          />
        </div>
      </li>
    </ul>
    <div class="flex flex-wrap items-center gap-2">
      <Button
        data-testid="ai-tool-parameter-add"
        :label="t('CRM_AI_TOOLS.PARAMETERS.ADD')"
        icon="i-lucide-plus"
        variant="faded"
        size="sm"
        type="button"
        :disabled="parameters.length >= TOOL_LIMITS.PARAMETERS"
        @click="add"
      />
      <span class="text-xs text-n-slate-11">
        {{
          t('CRM_AI_TOOLS.PARAMETERS.LIMIT', { max: TOOL_LIMITS.PARAMETERS })
        }}
      </span>
    </div>
  </section>
</template>
