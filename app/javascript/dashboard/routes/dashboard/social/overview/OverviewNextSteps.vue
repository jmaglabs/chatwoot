<script setup>
// What the account has not tried yet, each with its first step, in place of
// blocks full of zeros. Only what the person may open.
import { computed } from 'vue';
import { RouterLink } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useRouteAccess } from 'dashboard/composables/useRouteAccess';
import { usePostWays } from './usePostWays';

const props = defineProps({
  // The blocks of the API; null for who may not open their pages.
  publications: { type: Object, default: null },
  automations: { type: Object, default: null },
  // Some Instagram or page of Facebook connected: where the stories go.
  hasInboxes: { type: Boolean, default: false },
});

const { t } = useI18n();
const { wayTo } = useRouteAccess();
const { newPost } = usePostWays();

const steps = computed(() => {
  const { publications, automations } = props;
  return [
    {
      key: 'FIRST_POST',
      wanted: publications && !publications.any,
      icon: 'i-lucide-calendar-plus',
      title: t('SOCIAL_OVERVIEW.NEXT_STEPS.FIRST_POST.TITLE'),
      text: t('SOCIAL_OVERVIEW.NEXT_STEPS.FIRST_POST.TEXT'),
      action: t('SOCIAL_OVERVIEW.NEXT_STEPS.FIRST_POST.ACTION'),
      way: newPost,
    },
    {
      key: 'STORY_RULE',
      wanted:
        publications &&
        props.hasInboxes &&
        publications.story_rules.total === 0,
      icon: 'i-lucide-circle-dashed',
      title: t('SOCIAL_OVERVIEW.NEXT_STEPS.STORY_RULE.TITLE'),
      text: t('SOCIAL_OVERVIEW.NEXT_STEPS.STORY_RULE.TEXT'),
      action: t('SOCIAL_OVERVIEW.NEXT_STEPS.STORY_RULE.ACTION'),
      way: () => wayTo('social_story_rules_new'),
    },
    {
      key: 'AUTOMATION',
      wanted: automations && automations.total === 0,
      icon: 'i-lucide-zap',
      title: t('SOCIAL_OVERVIEW.NEXT_STEPS.AUTOMATION.TITLE'),
      text: t('SOCIAL_OVERVIEW.NEXT_STEPS.AUTOMATION.TEXT'),
      action: t('SOCIAL_OVERVIEW.NEXT_STEPS.AUTOMATION.ACTION'),
      way: () => wayTo('instagram_comment_automations_new'),
    },
    {
      key: 'LIBRARY',
      wanted: publications && publications.files === 0,
      icon: 'i-lucide-images',
      title: t('SOCIAL_OVERVIEW.NEXT_STEPS.LIBRARY.TITLE'),
      text: t('SOCIAL_OVERVIEW.NEXT_STEPS.LIBRARY.TEXT'),
      action: t('SOCIAL_OVERVIEW.NEXT_STEPS.LIBRARY.ACTION'),
      way: () => wayTo('social_library'),
    },
  ]
    .filter(step => step.wanted)
    .map(step => ({ ...step, to: step.way() }))
    .filter(step => step.to);
});
</script>

<!-- eslint-disable-next-line vue/no-root-v-if -->
<template>
  <section
    v-if="steps.length"
    class="flex flex-col min-w-0 gap-3"
    data-next-steps
  >
    <h2 class="m-0 text-xs font-medium tracking-wide uppercase text-n-slate-10">
      {{ t('SOCIAL_OVERVIEW.NEXT_STEPS.TITLE') }}
    </h2>
    <ul class="grid gap-3 p-0 m-0 list-none sm:grid-cols-2 lg:grid-cols-4">
      <!-- On a phone the icon goes beside the text: four steps stay short. -->
      <li
        v-for="step in steps"
        :key="step.key"
        class="flex items-start min-w-0 gap-3 p-4 sm:flex-col sm:gap-2 rounded-xl bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
        :data-next-step="step.key"
      >
        <span
          class="flex items-center justify-center flex-shrink-0 rounded-lg size-9 bg-n-alpha-2 text-n-slate-11"
          aria-hidden="true"
        >
          <span class="size-4" :class="step.icon" />
        </span>
        <div class="flex flex-col items-start flex-1 min-w-0 gap-1 sm:gap-2">
          <h3 class="m-0 text-sm font-medium break-words text-n-slate-12">
            {{ step.title }}
          </h3>
          <p class="flex-1 m-0 text-sm break-words text-n-slate-11">
            {{ step.text }}
          </p>
          <RouterLink
            :to="step.to"
            class="inline-flex items-center gap-1 text-sm font-medium text-n-brand hover:underline"
          >
            {{ step.action }}
            <span
              class="flex-shrink-0 i-lucide-arrow-right size-3.5 rtl:rotate-180"
            />
          </RouterLink>
        </div>
      </li>
    </ul>
  </section>
</template>
