<script setup>
import TemplateMeta from './TemplateMeta.vue';
import { readableName } from './helpers';

// Name of the chosen template, with the one Meta knows it by.
defineProps({
  template: { type: Object, required: true },
});
</script>

<template>
  <div class="flex flex-col min-w-0 gap-1">
    <h2
      class="mb-0 text-base font-medium leading-6 [overflow-wrap:anywhere] text-n-slate-12"
    >
      {{ readableName(template.name) }}
    </h2>
    <div class="flex flex-wrap items-center gap-x-3 gap-y-1">
      <TemplateMeta :template="template" />
      <code
        class="p-0 text-xs bg-transparent border-0 [overflow-wrap:anywhere] text-n-slate-10"
        data-test-id="template-technical-name"
        >{{ template.name }}</code
      >
    </div>
  </div>
</template>
