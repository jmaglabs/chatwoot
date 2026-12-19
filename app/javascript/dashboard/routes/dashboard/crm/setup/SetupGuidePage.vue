<script setup>
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import Button from 'dashboard/components-next/button/Button.vue';
import CrmPageLayout from '../components/CrmPageLayout.vue';
import { ROUTES } from '../aiAgents/helpers';
import { GUIDE_STEPS } from './helpers';

// The full guide to turn the AI on, from the first visit to the agent
// answering customers. The text lives in the translations (CRM_SETUP.GUIDE),
// so it is the same for every account and needs no external link.

const { t } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();

const key = (id, field) => `CRM_SETUP.GUIDE.STEPS.${id}.${field}`;
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_SETUP.GUIDE.TITLE')"
    :description="t('CRM_SETUP.GUIDE.DESCRIPTION')"
  >
    <template #actions>
      <Button
        data-testid="setup-guide-open-setup"
        :label="t('CRM_SETUP.GUIDE.OPEN_SETUP')"
        icon="i-lucide-list-checks"
        slate
        faded
        sm
        type="button"
        @click="router.push(accountScopedRoute(ROUTES.SETUP))"
      />
    </template>

    <p
      class="px-4 py-3 mb-0 rounded-xl bg-n-slate-3 text-n-slate-11 text-body-main break-words"
      data-testid="setup-guide-examples"
    >
      {{ t('CRM_SETUP.GUIDE.EXAMPLES_NOTE') }}
    </p>

    <ol class="flex flex-col gap-3 m-0 list-none" data-testid="setup-guide">
      <li
        v-for="(step, index) in GUIDE_STEPS"
        :key="step.id"
        :data-testid="`setup-guide-step-${step.id}`"
        class="flex flex-col gap-2 p-4 min-w-0 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
      >
        <h2 class="mb-0 text-heading-3 text-n-slate-12 break-words">
          {{
            t('CRM_SETUP.STEP_LABEL', {
              number: index + 1,
              name: t(key(step.id, 'TITLE')),
            })
          }}
        </h2>
        <p class="mb-0 text-label-small text-n-slate-11 break-words">
          {{ t(key(step.id, 'WHERE')) }}
        </p>
        <p class="mb-0 text-body-main text-n-slate-12 break-words">
          {{ t(key(step.id, 'TEXT')) }}
        </p>
        <p
          v-if="step.example"
          class="px-3 py-2 mb-0 rounded-lg bg-n-alpha-1 text-body-main text-n-slate-11 break-words"
        >
          {{ t(key(step.id, 'EXAMPLE')) }}
        </p>
      </li>
    </ol>
  </CrmPageLayout>
</template>
