<script setup>
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import Button from 'dashboard/components-next/button/Button.vue';
import { ROUTES } from '../aiAgents/helpers';

// Step 3: what the first agent needs (the company knowledge) and where to
// create it. Both open in another tab so this page keeps its place.
defineProps({
  hasKey: { type: Boolean, default: false },
  agentsCount: { type: Number, default: 0 },
});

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
