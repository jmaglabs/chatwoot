<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { Handle, Position } from '@vue-flow/core';
import Icon from 'dashboard/components-next/icon/Icon.vue';

// Where the chatbot starts: its triggers, and one point to pull a line from
// to the first block.
const props = defineProps({
  data: { type: Object, required: true },
});
// Vue Flow also passes the state of the node; it is not for the page.
defineOptions({ inheritAttrs: false });
const { t } = useI18n();

const triggers = computed(() =>
  (props.data.triggers || []).map(trigger => {
    const name = t(`CRM_CHATBOTS.TRIGGERS.TYPES.${trigger.type}`);
    const words = (trigger.keywords || []).join(', ');
    return words ? `${name}: ${words}` : name;
  })
);
</script>

<template>
  <article
    class="relative flex flex-col w-56 border shadow-sm rounded-xl bg-n-solid-1"
    :class="
      data.isSelected
        ? 'border-n-blue-9 ring-2 ring-n-blue-9/20'
        : 'border-n-teal-8'
    "
    data-test="flow-start"
  >
    <header class="flex items-center gap-2 p-3 pb-2">
      <span
        class="flex items-center justify-center flex-shrink-0 rounded-lg size-7 bg-n-teal-3 text-n-teal-11"
      >
        <Icon icon="i-lucide-zap" class="size-4" />
      </span>
      <span class="text-sm font-medium truncate text-n-slate-12">
        {{ t('CRM_CHATBOTS.TRIGGERS.TITLE') }}
      </span>
    </header>
    <ul class="flex flex-col gap-0.5 px-3 pb-2 m-0 text-xs list-none">
      <li
        v-for="(trigger, index) in triggers"
        :key="index"
        class="break-words text-n-slate-11 line-clamp-2"
      >
        {{ trigger }}
      </li>
      <li v-if="!triggers.length" class="text-n-ruby-11">
        {{ t('CRM_CHATBOTS.CANVAS.NO_TRIGGER') }}
      </li>
    </ul>
    <div
      class="relative flex items-center py-1.5 ps-3 pe-4 text-xs font-medium border-t border-n-weak text-n-slate-12"
    >
      {{ t('CRM_CHATBOTS.EDITOR.START_HERE') }}
      <Handle
        id="start"
        type="source"
        :position="Position.Right"
        class="chatbot-handle"
        :class="{ 'chatbot-handle--empty': !data.hasStart }"
      />
    </div>
  </article>
</template>
