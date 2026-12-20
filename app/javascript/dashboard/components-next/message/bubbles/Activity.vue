<script setup>
import { computed } from 'vue';
import { useMessageTimestamp } from 'shared/composables/useMessageTimestamp';
import BaseBubble from './Base.vue';
import { useMessageContext } from '../provider.js';

const messageTime = useMessageTimestamp();

const { content, createdAt } = useMessageContext();

const readableTime = computed(() => messageTime(createdAt.value));
</script>

<template>
  <BaseBubble
    v-tooltip.top="readableTime"
    class="px-3 py-1 !rounded-xl flex min-w-0 items-center gap-2"
    data-bubble-name="activity"
  >
    <span :title="content">{{ content }}</span>
  </BaseBubble>
</template>
