<script setup>
import { computed, inject } from 'vue';
import { useI18n } from 'vue-i18n';
import CodeBlock from './CodeBlock.vue';
import { curlSample, javascriptSample } from '../helpers/request';

const props = defineProps({
  operation: { type: Object, required: true },
  base: { type: String, required: true },
});

const { t } = useI18n();
// Shared by every route, so the choice stays when you go to another one.
const language = inject('sampleLanguage');

const LANGUAGES = [
  { key: 'bash', label: 'cURL', sample: curlSample },
  { key: 'javascript', label: 'JavaScript', sample: javascriptSample },
];

const code = computed(() =>
  LANGUAGES.find(({ key }) => key === language.value).sample(
    props.operation,
    props.base
  )
);
</script>

<template>
  <CodeBlock :code="code" :language="language">
    <template #title>
      <div
        class="flex gap-1 -ms-2"
        role="group"
        :aria-label="t('API_REFERENCE.SAMPLE.LANGUAGE')"
      >
        <button
          v-for="{ key, label } in LANGUAGES"
          :key="key"
          type="button"
          class="px-2 h-7 text-xs font-medium rounded-md focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
          :class="
            key === language
              ? 'bg-white/15 text-white'
              : 'text-white/60 hover:text-white'
          "
          :aria-pressed="key === language"
          @click="language = key"
        >
          {{ label }}
        </button>
      </div>
    </template>
  </CodeBlock>
</template>
