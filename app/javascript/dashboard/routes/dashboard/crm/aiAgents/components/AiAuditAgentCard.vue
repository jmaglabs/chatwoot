<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import AiAuditScore from './AiAuditScore.vue';
import { scoreText } from '../audit';

// One attendant (a person or an AI agent) in the report of a day: the score,
// what was rated, the weakest criterion and up to 3 tips to improve, each
// with the excerpt that shows it and a link to the conversation.
const props = defineProps({
  agent: { type: Object, required: true },
});

const { t, locale } = useI18n();
const { accountScopedRoute } = useAccount();

const typeLabel = computed(() =>
  props.agent.type === 'ai'
    ? t('CRM_AI_AUDIT.AGENT.TYPE_AI')
    : t('CRM_AI_AUDIT.AGENT.TYPE_HUMAN')
);
const name = computed(
  () => props.agent.name || t('CRM_AI_AUDIT.AGENT.NO_NAME')
);
const counts = computed(() => {
  const parts = [
    t(
      'CRM_AI_AUDIT.AGENT.REVIEWS',
      { n: props.agent.reviews },
      props.agent.reviews
    ),
  ];
  if (props.agent.calls) {
    parts.push(
      t('CRM_AI_AUDIT.AGENT.CALLS', { n: props.agent.calls }, props.agent.calls)
    );
  }
  return parts.join(' · ');
});
const missed = computed(() => props.agent.missed_without_callback || 0);
const weakest = computed(() =>
  props.agent.weakest
    ? t('CRM_AI_AUDIT.AGENT.WEAKEST', {
        name: props.agent.weakest.name,
        score: scoreText(props.agent.weakest.score, locale.value),
      })
    : ''
);
const conversationLink = tip =>
  tip.conversation_id
    ? accountScopedRoute('inbox_conversation', {
        conversation_id: tip.conversation_id,
      })
    : null;
</script>

<template>
  <li
    data-testid="audit-agent"
    class="flex flex-col min-w-0 gap-2 p-4 rounded-xl bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
  >
    <div class="flex items-start gap-3">
      <div class="flex flex-col flex-1 min-w-0 gap-0.5">
        <h3
          data-testid="audit-agent-name"
          class="mb-0 text-sm font-medium break-words text-n-slate-12"
        >
          {{ name }}
        </h3>
        <p class="mb-0 text-xs break-words text-n-slate-11">
          {{ typeLabel }} · {{ counts }}
        </p>
      </div>
      <AiAuditScore :score="agent.score" />
    </div>
    <p
      v-if="weakest"
      data-testid="audit-agent-weakest"
      class="mb-0 text-sm break-words text-n-slate-12"
    >
      {{ weakest }}
    </p>
    <p
      v-if="missed"
      data-testid="audit-agent-missed"
      class="mb-0 text-sm break-words text-n-amber-11"
    >
      {{ t('CRM_AI_AUDIT.AGENT.MISSED', { n: missed }, missed) }}
    </p>
    <div v-if="agent.tips?.length" class="flex flex-col min-w-0 gap-2">
      <h4 class="mb-0 text-xs font-medium text-n-slate-11">
        {{ t('CRM_AI_AUDIT.AGENT.TIPS') }}
      </h4>
      <ul class="flex flex-col min-w-0 gap-2 m-0 list-none">
        <li
          v-for="tip in agent.tips"
          :key="tip.review_id"
          data-testid="audit-agent-tip"
          class="flex flex-col min-w-0 gap-1 p-3 rounded-lg bg-n-alpha-1"
        >
          <div class="flex items-start gap-2">
            <p class="flex-1 min-w-0 mb-0 text-sm break-words text-n-slate-12">
              {{ tip.text }}
            </p>
            <AiAuditScore :score="tip.score" />
          </div>
          <blockquote
            v-if="tip.excerpt"
            data-testid="audit-agent-excerpt"
            class="m-0 text-xs italic break-words text-n-slate-11 ps-2 border-s-2 border-n-weak"
          >
            {{ t('CRM_AI_AUDIT.AGENT.EXCERPT', { text: tip.excerpt }) }}
          </blockquote>
          <RouterLink
            v-if="conversationLink(tip)"
            data-testid="audit-agent-link"
            :to="conversationLink(tip)"
            class="self-start text-xs font-medium break-words text-n-blue-11 hover:underline"
          >
            {{
              t('CRM_AI_AUDIT.OPEN_CONVERSATION', { id: tip.conversation_id })
            }}
          </RouterLink>
          <span
            v-else-if="tip.channel === 'call'"
            class="text-xs text-n-slate-11"
          >
            {{ t('CRM_AI_AUDIT.AGENT.CALL_TIP') }}
          </span>
        </li>
      </ul>
    </div>
  </li>
</template>
