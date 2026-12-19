<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import Button from 'dashboard/components-next/button/Button.vue';
import { ROUTES } from '../aiAgents/helpers';

// Step 4: what is ready, what is missing and how the agent starts answering.
const props = defineProps({
  summary: { type: Object, default: () => ({}) },
});
const { t } = useI18n();
const router = useRouter();
const { accountId } = useAccount();

// The full guide opens in another tab, like the other links of the setup, so
// this page keeps its place.
const openGuide = () => {
  const { href } = router.resolve({
    name: ROUTES.SETUP_GUIDE,
    params: { accountId: accountId.value },
  });
  window.open(href, '_blank', 'noopener');
};

const checks = computed(() => [
  {
    key: 'channels',
    label: t('CRM_SETUP.DONE.CHECK_CHANNELS'),
    done: (props.summary.inboxes || []).length > 0,
  },
  {
    key: 'key',
    label: t('CRM_SETUP.DONE.CHECK_KEY'),
    done: (props.summary.ai_providers || []).length > 0,
  },
  {
    key: 'budget',
    label: t('CRM_SETUP.DONE.CHECK_BUDGET'),
    done: Number(props.summary.monthly_budget_cents) > 0,
    optional: true,
  },
  {
    key: 'agent',
    label: t('CRM_SETUP.DONE.CHECK_AGENT'),
    done: Number(props.summary.ai_agents_count) > 0,
  },
]);

// Optional items do not count: the title only says "all set" when nothing
// required is missing.
const allDone = computed(() =>
  checks.value.every(check => check.done || check.optional)
);

const nextSteps = computed(() => [
  t('CRM_SETUP.DONE.NEXT_TEST'),
  t('CRM_SETUP.DONE.NEXT_INBOX'),
  t('CRM_SETUP.DONE.NEXT_ON'),
  t('CRM_SETUP.DONE.NEXT_WATCH'),
]);
</script>

<template>
  <section class="flex flex-col gap-4" data-testid="setup-done">
    <div class="flex flex-col gap-1 min-w-0">
      <h2
        class="mb-0 text-heading-2 text-n-slate-12 break-words"
        data-testid="setup-done-title"
      >
        {{
          allDone
            ? t('CRM_SETUP.DONE.TITLE')
            : t('CRM_SETUP.DONE.TITLE_PENDING')
        }}
      </h2>
      <p class="mb-0 text-body-main text-n-slate-11 break-words">
        {{ t('CRM_SETUP.DONE.HELP') }}
      </p>
    </div>

    <ul class="flex flex-col gap-2 m-0 list-none">
      <li
        v-for="check in checks"
        :key="check.key"
        :data-testid="`setup-check-${check.key}`"
        :data-done="check.done"
        class="flex items-start min-w-0 gap-2 text-body-main text-n-slate-12"
      >
        <span
          class="flex-shrink-0 size-4 mt-0.5"
          :class="
            check.done
              ? 'i-lucide-circle-check text-n-teal-10'
              : 'i-lucide-circle text-n-slate-9'
          "
        />
        <span class="min-w-0 break-words">
          {{ check.label }}
          <span v-if="check.optional" class="text-n-slate-11">
            ({{ t('CRM_SETUP.DONE.OPTIONAL') }})
          </span>
        </span>
      </li>
    </ul>

    <div
      class="flex flex-col gap-2 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
    >
      <h3 class="mb-0 text-heading-3 text-n-slate-12 break-words">
        {{ t('CRM_SETUP.DONE.NEXT_TITLE') }}
      </h3>
      <ol class="flex flex-col gap-1 m-0 ps-5 list-decimal">
        <li
          v-for="step in nextSteps"
          :key="step"
          class="text-body-main text-n-slate-11 break-words"
        >
          {{ step }}
        </li>
      </ol>
      <div>
        <Button
          data-testid="setup-done-guide"
          :label="t('CRM_SETUP.GUIDE.OPEN')"
          icon="i-lucide-book-open"
          slate
          faded
          sm
          type="button"
          @click="openGuide"
        />
      </div>
    </div>
  </section>
</template>
