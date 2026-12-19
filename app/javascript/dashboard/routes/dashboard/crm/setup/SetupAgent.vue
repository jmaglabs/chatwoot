<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import Button from 'dashboard/components-next/button/Button.vue';
import { ROUTES } from '../aiAgents/helpers';
import SetupAssistant from './SetupAssistant.vue';

// Step 3: the assistant that interviews the administrator and proposes the
// company knowledge and the first agent, or the screens to do it by hand.
// Those open in another tab so this page keeps its place.
const props = defineProps({
  hasKey: { type: Boolean, default: false },
  agentsCount: { type: Number, default: 0 },
  // Providers the assistant may use: [{ id, model }], cheapest first.
  assistantProviders: { type: Array, default: () => [] },
});
const emit = defineEmits(['changed']);

// The "rather do it yourself" title only makes sense under the assistant.
const showAssistant = computed(
  () => props.hasKey && props.assistantProviders.length > 0
);

const { t } = useI18n();
const router = useRouter();
const { accountId } = useAccount();

const openInNewTab = name => {
  const { href } = router.resolve({
    name,
    params: { accountId: accountId.value },
  });
  window.open(href, '_blank', 'noopener');
};
</script>

<template>
  <section class="flex flex-col gap-4" data-testid="setup-agent">
    <div class="flex flex-col gap-1 min-w-0">
      <h2 class="mb-0 text-heading-2 text-n-slate-12 break-words">
        {{ t('CRM_SETUP.AGENT.TITLE') }}
      </h2>
      <p class="mb-0 text-body-main text-n-slate-11 break-words">
        {{ t('CRM_SETUP.AGENT.HELP') }}
      </p>
    </div>

    <p
      v-if="!hasKey"
      class="px-4 py-3 mb-0 rounded-xl bg-n-amber-3 text-n-amber-11 text-body-main break-words"
      data-testid="setup-agent-need-key"
    >
      {{ t('CRM_SETUP.AGENT.NEED_KEY') }}
    </p>
    <p
      v-if="agentsCount"
      class="px-4 py-3 mb-0 rounded-xl bg-n-teal-3 text-n-teal-11 text-body-main break-words"
      data-testid="setup-agent-count"
    >
      {{ t('CRM_SETUP.AGENT.HAS_AGENTS', { count: agentsCount }) }}
    </p>

    <SetupAssistant
      v-if="showAssistant"
      :providers="assistantProviders"
      @created="emit('changed')"
    />

    <h3
      v-if="showAssistant"
      class="mb-0 text-heading-3 text-n-slate-12 break-words"
      data-testid="setup-agent-manual"
    >
      {{ t('CRM_SETUP.AGENT.MANUAL_TITLE') }}
    </h3>

    <div
      class="flex flex-col gap-2 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
    >
      <h3 class="mb-0 text-heading-3 text-n-slate-12 break-words">
        {{ t('CRM_SETUP.AGENT.KNOWLEDGE_TITLE') }}
      </h3>
      <p class="mb-0 text-body-main text-n-slate-11 break-words">
        {{ t('CRM_SETUP.AGENT.KNOWLEDGE_HELP') }}
      </p>
      <div>
        <Button
          data-testid="setup-agent-knowledge"
          :label="t('CRM_SETUP.AGENT.KNOWLEDGE_OPEN')"
          icon="i-lucide-external-link"
          slate
          faded
          sm
          type="button"
          @click="openInNewTab(ROUTES.KNOWLEDGE)"
        />
      </div>
    </div>

    <div
      class="flex flex-col gap-2 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
    >
      <h3 class="mb-0 text-heading-3 text-n-slate-12 break-words">
        {{ t('CRM_SETUP.AGENT.NEW_TITLE') }}
      </h3>
      <p class="mb-0 text-body-main text-n-slate-11 break-words">
        {{ t('CRM_SETUP.AGENT.NEW_HELP') }}
      </p>
      <div>
        <Button
          data-testid="setup-agent-new"
          :label="t('CRM_SETUP.AGENT.NEW_OPEN')"
          icon="i-lucide-external-link"
          sm
          type="button"
          :disabled="!hasKey"
          @click="openInNewTab(ROUTES.NEW)"
        />
      </div>
    </div>
  </section>
</template>
