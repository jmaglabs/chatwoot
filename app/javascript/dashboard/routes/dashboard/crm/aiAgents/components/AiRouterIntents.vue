<script setup>
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import { ROUTER_LIMITS, emptyIntent, withAgent } from '../routers';

// Subjects of one router: each one with its agent, when to choose it, example
// sentences and, optionally, the stage the card goes to. The order does not matter.
const props = defineProps({
  // AI agents of the account.
  agents: { type: Array, required: true },
  // Funnels of the account, with their stages.
  funnels: { type: Array, default: () => [] },
  fieldClass: { type: String, default: '' },
});
const intents = defineModel({ type: Array, required: true });
const { t } = useI18n();

const agentLabel = agent =>
  agent.enabled
    ? agent.name
    : t('CRM_AI_ROUTERS.FORM.AGENT_OFF', { name: agent.name });
const stageLabel = (funnel, stage) => `${funnel.name} › ${stage.name}`;

const add = () => {
  intents.value = [...intents.value, emptyIntent()];
};
const remove = key => {
  intents.value = intents.value.filter(intent => intent.key !== key);
};
const chooseAgent = (key, event) => {
  const agentId = Number(event.target.value);
  intents.value = intents.value.map(intent =>
    intent.key === key ? withAgent(intent, agentId, props.agents) : intent
  );
};
</script>

<template>
  <section class="flex flex-col gap-3">
    <div class="flex flex-col gap-1">
      <h2 class="mb-0 text-sm font-medium text-n-slate-12">
        {{ t('CRM_AI_ROUTERS.FORM.INTENTS') }}
      </h2>
      <p class="mb-0 text-xs text-n-slate-11">
        {{ t('CRM_AI_ROUTERS.FORM.INTENTS_HELP') }}
      </p>
    </div>
    <ul v-if="intents.length" class="flex flex-col gap-3 m-0 list-none">
      <li
        v-for="intent in intents"
        :key="intent.key"
        data-testid="ai-router-intent"
        class="flex flex-col gap-3 p-4 border rounded-xl border-n-weak"
      >
        <div class="flex items-end gap-2">
          <label
            class="flex flex-col flex-1 min-w-0 gap-1 text-sm text-n-slate-12"
          >
            {{ t('CRM_AI_ROUTERS.FORM.INTENT_AGENT') }}
            <select
              :value="intent.agent_id || ''"
              data-testid="ai-router-intent-agent"
              class="ltr:pr-6 rtl:pl-6"
              :class="fieldClass"
              @change="event => chooseAgent(intent.key, event)"
            >
              <option value="" disabled>
                {{ t('CRM_AI_ROUTERS.FORM.CHOOSE_AGENT') }}
              </option>
              <option v-for="agent in agents" :key="agent.id" :value="agent.id">
                {{ agentLabel(agent) }}
              </option>
            </select>
          </label>
          <Button
            data-testid="ai-router-intent-remove"
            :aria-label="
              t('CRM_AI_ROUTERS.FORM.REMOVE_INTENT', { name: intent.name })
            "
            icon="i-lucide-trash-2"
            variant="ghost"
            color="slate"
            size="sm"
            type="button"
            class="mb-5 shrink-0"
            @click="remove(intent.key)"
          />
        </div>
        <label class="flex flex-col gap-1 text-sm text-n-slate-12">
          {{ t('CRM_AI_ROUTERS.FORM.INTENT_NAME') }}
          <input
            v-model="intent.name"
            data-testid="ai-router-intent-name"
            type="text"
            :maxlength="ROUTER_LIMITS.INTENT_NAME"
            :placeholder="t('CRM_AI_ROUTERS.FORM.INTENT_NAME_PLACEHOLDER')"
            :class="fieldClass"
          />
        </label>
        <label class="flex flex-col gap-1 text-sm text-n-slate-12">
          {{ t('CRM_AI_ROUTERS.FORM.INTENT_DESCRIPTION') }}
          <textarea
            v-model="intent.description"
            data-testid="ai-router-intent-description"
            rows="2"
            :maxlength="ROUTER_LIMITS.INTENT_DESCRIPTION"
            :placeholder="
              t('CRM_AI_ROUTERS.FORM.INTENT_DESCRIPTION_PLACEHOLDER')
            "
            :class="fieldClass"
          />
        </label>
        <label class="flex flex-col gap-1 text-sm text-n-slate-12">
          {{ t('CRM_AI_ROUTERS.FORM.INTENT_EXAMPLES') }}
          <textarea
            v-model="intent.examples"
            data-testid="ai-router-intent-examples"
            rows="2"
            :placeholder="t('CRM_AI_ROUTERS.FORM.INTENT_EXAMPLES_PLACEHOLDER')"
            :class="fieldClass"
          />
        </label>
        <label
          v-if="funnels.length || intent.stage_id"
          class="flex flex-col gap-1 text-sm text-n-slate-12"
        >
          {{ t('CRM_AI_ROUTERS.FORM.INTENT_STAGE') }}
          <select
            v-model="intent.stage_id"
            data-testid="ai-router-intent-stage"
            class="ltr:pr-6 rtl:pl-6"
            :class="fieldClass"
          >
            <option :value="null">
              {{ t('CRM_AI_ROUTERS.FORM.NO_STAGE') }}
            </option>
            <optgroup
              v-for="funnel in funnels"
              :key="funnel.id"
              :label="funnel.name"
            >
              <option
                v-for="stage in funnel.stages"
                :key="stage.id"
                :value="stage.id"
              >
                {{ stageLabel(funnel, stage) }}
              </option>
            </optgroup>
          </select>
          <span class="text-xs text-n-slate-11">
            {{ t('CRM_AI_ROUTERS.FORM.INTENT_STAGE_HELP') }}
          </span>
        </label>
      </li>
    </ul>
    <Button
      v-if="intents.length < ROUTER_LIMITS.INTENTS"
      data-testid="ai-router-intent-add"
      :label="t('CRM_AI_ROUTERS.FORM.ADD_INTENT')"
      icon="i-lucide-plus"
      variant="faded"
      color="slate"
      size="sm"
      type="button"
      class="self-start"
      @click="add"
    />
  </section>
</template>
