<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';

// One agent in the Organograma: whether it is on, what it does and how it
// works. The buttons only open it; nothing is changed here.
const props = defineProps({
  // The agent as the API sends it (crm/ai_agents).
  agent: { type: Object, required: true },
  // Names of the colleagues it may ask a question.
  consults: { type: Array, default: () => [] },
});

const emit = defineEmits(['talk', 'open']);

const { t } = useI18n();

const toolChoices = computed(() => props.agent.tool_choices || []);
const inboxCount = computed(() => (props.agent.inboxes || []).length);
const acts = computed(() =>
  toolChoices.value.some(choice => choice.mode === 'action')
);
</script>

<template>
  <li
    class="flex flex-col min-w-0 gap-2 p-3 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak bg-n-solid-1"
    :data-testid="`org-agent-${agent.id}`"
  >
    <div class="flex flex-wrap items-center gap-2">
      <h3
        class="min-w-0 mb-0 text-sm font-medium [overflow-wrap:anywhere] text-n-slate-12"
      >
        {{ agent.name }}
      </h3>
      <span
        class="px-2 py-0.5 text-xs rounded-full"
        :class="
          agent.enabled
            ? 'bg-n-teal-3 text-n-teal-11'
            : 'bg-n-slate-3 text-n-slate-11'
        "
        data-testid="org-agent-state"
      >
        {{ agent.enabled ? t('CRM_AI_ORG.ON') : t('CRM_AI_ORG.OFF') }}
      </span>
    </div>
    <p
      v-if="agent.routing_description"
      class="mb-0 text-sm break-words text-n-slate-11"
    >
      {{ agent.routing_description }}
    </p>
    <ul class="flex flex-col gap-0.5 p-0 m-0 text-xs list-none text-n-slate-11">
      <li v-if="inboxCount" data-testid="org-agent-inboxes">
        {{ t('CRM_AI_ORG.INBOXES', { count: inboxCount }) }}
      </li>
      <li v-if="toolChoices.length" data-testid="org-agent-tools">
        {{ t('CRM_AI_ORG.TOOLS', { count: toolChoices.length }) }}
      </li>
      <li v-if="acts" data-testid="org-agent-autonomy">
        {{
          agent.action_autonomy === 'auto'
            ? t('CRM_AI_ORG.ACTS_ALONE')
            : t('CRM_AI_ORG.ASKS_FIRST')
        }}
      </li>
      <li
        v-if="consults.length"
        class="break-words"
        data-testid="org-agent-consults"
      >
        {{ t('CRM_AI_ORG.CONSULTS', { names: consults.join(', ') }) }}
      </li>
    </ul>
    <div class="flex flex-wrap gap-2 mt-auto">
      <Button
        data-testid="org-agent-talk"
        :label="t('CRM_AI_ORG.TALK')"
        icon="i-lucide-message-square"
        variant="faded"
        size="xs"
        type="button"
        @click="emit('talk', agent)"
      />
      <Button
        data-testid="org-agent-open"
        :label="t('CRM_AI_ORG.OPEN')"
        variant="faded"
        color="slate"
        size="xs"
        type="button"
        @click="emit('open', agent)"
      />
    </div>
  </li>
</template>
