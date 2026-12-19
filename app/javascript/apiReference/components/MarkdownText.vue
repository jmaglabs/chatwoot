<script setup>
import { computed } from 'vue';
import { renderMarkdown } from '../helpers/highlight';

const props = defineProps({
  text: { type: String, default: '' },
  isGuide: { type: Boolean, default: false },
});

const html = computed(() => renderMarkdown(props.text));
</script>

<template>
  <div
    v-dompurify-html="html"
    class="api-text prose prose-bubble max-w-none break-words"
    :class="isGuide && 'api-text--guide'"
  />
</template>
