<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useClipboard } from '@vueuse/core';
import { highlight } from '../helpers/highlight';

const props = defineProps({
  code: { type: String, required: true },
  language: { type: String, default: 'json' },
  title: { type: String, default: '' },
  maxHeight: { type: String, default: 'max-h-[26rem]' },
});

const { t } = useI18n();
const { copy, copied } = useClipboard({ copiedDuring: 1500, legacy: true });
const html = computed(() => highlight(props.code, props.language));
</script>

<template>
  <section
    class="overflow-hidden rounded-xl border border-transparent dark:border-white/10 bg-[#1c1e24] text-[#e6e7ea]"
  >
    <header
      class="flex items-center justify-between gap-2 ps-4 pe-2 h-10 border-b border-white/10"
    >
      <slot name="title">
        <h3 class="m-0 text-xs font-medium truncate text-white/70">
          {{ title }}
        </h3>
      </slot>
      <button
        type="button"
        class="flex items-center gap-1 px-2 h-7 text-xs rounded-md shrink-0 text-white/70 hover:bg-white/10 hover:text-white focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
        @click="copy(code)"
      >
        <span
          class="size-3.5"
          :class="copied ? 'i-lucide-check' : 'i-lucide-copy'"
        />
        {{ copied ? t('API_REFERENCE.COPIED') : t('API_REFERENCE.COPY') }}
      </button>
    </header>
    <pre
      tabindex="0"
      class="m-0 p-4 overflow-auto font-mono text-xs leading-5 whitespace-pre focus-visible:outline focus-visible:outline-1 focus-visible:outline-white/40 focus-visible:-outline-offset-1"
      :class="maxHeight"
    ><code v-dompurify-html="html" class="api-code" /></pre>
  </section>
</template>
