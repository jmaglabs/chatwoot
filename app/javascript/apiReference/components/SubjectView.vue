<script setup>
import { useI18n } from 'vue-i18n';
import MarkdownText from './MarkdownText.vue';
import MethodBadge from './MethodBadge.vue';

defineProps({
  title: { type: String, required: true },
  description: { type: String, default: '' },
  operations: { type: Array, required: true },
});

const { t } = useI18n();
</script>

<template>
  <article class="max-w-3xl">
    <h1 class="mt-0 mb-2 text-2xl font-semibold text-n-slate-12">
      {{ title }}
    </h1>
    <MarkdownText
      v-if="description"
      :text="description"
      class="mb-6 !text-[15px]"
    />
    <ul
      class="p-0 m-0 overflow-hidden list-none border divide-y rounded-xl border-n-weak divide-n-weak bg-n-solid-1"
    >
      <li v-for="operation in operations" :key="operation.id">
        <a
          :href="`#/rota/${operation.id}`"
          class="flex items-start gap-3 px-4 py-3 no-underline hover:bg-n-alpha-1"
        >
          <MethodBadge :method="operation.method" class="mt-0.5" />
          <span class="flex-1 min-w-0">
            <span
              class="flex flex-wrap items-center gap-2 text-sm font-medium text-n-slate-12"
            >
              {{ operation.summary }}
              <span
                v-if="operation.isNew"
                class="px-1.5 py-px text-[11px] font-medium rounded bg-n-blue-3 text-n-blue-11"
              >
                {{ t('API_REFERENCE.NEW') }}
              </span>
            </span>
            <code
              class="block mt-0.5 font-mono text-xs break-all text-n-slate-11"
            >
              {{ operation.path }}
            </code>
          </span>
        </a>
      </li>
    </ul>
  </article>
</template>
