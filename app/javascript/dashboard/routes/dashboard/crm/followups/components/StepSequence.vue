<script setup>
import { inject } from 'vue';
import { useI18n } from 'vue-i18n';
import StepCard from './StepCard.vue';
import StepInserter from './StepInserter.vue';
import { childBranches } from '../helpers/stepTree';

// A list of steps drawn top to bottom with lines between them and a "+" in
// every gap. Steps with branches show one column per branch, each with its own
// list (this component again).
defineProps({
  steps: { type: Array, default: () => [] },
  parentId: { type: String, default: null },
  branch: { type: String, default: null },
  depth: { type: Number, default: 1 },
});

const { t } = useI18n();
const builder = inject('followupBuilder');
</script>

<template>
  <div class="flex flex-col items-center">
    <div class="w-px h-4 bg-n-slate-6" aria-hidden="true" />
    <StepInserter
      :parent-id="parentId"
      :branch="branch"
      :index="0"
      :depth="depth"
    />
    <p
      v-if="!steps.length && parentId"
      class="max-w-[14rem] mt-2 mb-0 text-xs text-center text-n-slate-10"
    >
      {{ t('CRM_FOLLOWUPS.BUILDER.EMPTY_BRANCH') }}
    </p>
    <template v-for="(step, index) in steps" :key="step.id">
      <div class="w-px h-4 bg-n-slate-6" aria-hidden="true" />
      <StepCard :step="step" />
      <div v-if="childBranches(step).length" class="flex flex-col items-center">
        <div class="w-px h-4 bg-n-slate-6" aria-hidden="true" />
        <div
          class="flex items-start gap-6 px-4 pt-3 pb-4 border border-dashed rounded-2xl border-n-weak"
        >
          <section
            v-for="child in childBranches(step)"
            :key="child.key"
            class="flex flex-col items-center min-w-[18rem]"
            :aria-label="builder.branchLabel(step, child.key)"
            data-test="step-branch"
          >
            <span
              class="px-2 py-0.5 text-xs font-medium rounded-full bg-n-alpha-2 text-n-slate-12"
            >
              {{ builder.branchLabel(step, child.key) }}
            </span>
            <StepSequence
              :steps="child.steps"
              :parent-id="step.id"
              :branch="child.key"
              :depth="depth + 1"
            />
          </section>
        </div>
      </div>
      <template v-if="step.type !== 'end'">
        <div class="w-px h-4 bg-n-slate-6" aria-hidden="true" />
        <StepInserter
          :parent-id="parentId"
          :branch="branch"
          :index="index + 1"
          :depth="depth"
        />
      </template>
    </template>
  </div>
</template>
