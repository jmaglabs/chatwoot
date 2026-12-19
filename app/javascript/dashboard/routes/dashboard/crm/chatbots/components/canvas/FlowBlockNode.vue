<script setup>
import { computed, inject } from 'vue';
import { useI18n } from 'vue-i18n';
import { Handle, Position } from '@vue-flow/core';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import { BLOCK_ICONS } from '../../helpers/constants';
import { blockExits } from '../../helpers/flow';
import { useBlockText } from '../../composables/useBlockText';

// One block on the canvas. A line comes in on the left; each exit has its
// own point on the right to pull a line from.
const props = defineProps({
  id: { type: String, required: true },
  data: { type: Object, required: true },
});
// Vue Flow also passes the state of the node; it is not for the page.
defineOptions({ inheritAttrs: false });
const { t } = useI18n();
const editor = inject('chatbotEditor');
const text = useBlockText(editor);

const block = computed(() => props.data.block);
const problems = computed(() => editor.errors.value[props.id] || []);
const summary = computed(() => text.summary(block.value));
const exits = computed(() => blockExits(block.value));

const frameClass = computed(() => {
  if (problems.value.length) return 'border-n-ruby-8';
  if (props.data.isSelected) return 'border-n-blue-9 ring-2 ring-n-blue-9/20';
  if (props.data.isCurrent) return 'border-n-teal-9 ring-2 ring-n-teal-9/20';
  return 'border-n-weak';
});
</script>

<template>
  <article
    class="relative flex flex-col w-64 border shadow-sm group rounded-xl bg-n-solid-1"
    :class="frameClass"
    :data-block="id"
    data-test="flow-node"
  >
    <Handle
      id="in"
      type="target"
      :position="Position.Left"
      class="chatbot-handle"
    />
    <header class="flex items-start gap-2 p-3 pb-2">
      <span
        class="flex items-center justify-center flex-shrink-0 rounded-lg size-7 bg-n-alpha-2 text-n-slate-12"
      >
        <Icon :icon="BLOCK_ICONS[block.type]" class="size-4" />
      </span>
      <span class="flex flex-col flex-1 min-w-0 gap-1">
        <span class="text-sm font-medium truncate text-n-slate-12">
          {{ data.number }}. {{ t(`CRM_CHATBOTS.BLOCKS.${block.type}`) }}
        </span>
        <span
          v-if="data.isStart || data.isCurrent"
          class="flex flex-wrap gap-1"
        >
          <span
            v-if="data.isStart"
            class="px-2 py-0.5 text-xs rounded-full bg-n-teal-3 text-n-teal-11"
          >
            {{ t('CRM_CHATBOTS.EDITOR.START_HERE') }}
          </span>
          <span
            v-if="data.isCurrent"
            class="px-2 py-0.5 text-xs rounded-full bg-n-blue-3 text-n-blue-11"
          >
            {{ t('CRM_CHATBOTS.TEST.HERE') }}
          </span>
        </span>
      </span>
      <span
        class="flex gap-0.5 transition-opacity opacity-0 nodrag group-hover:opacity-100 focus-within:opacity-100"
        :class="{ 'opacity-100': data.isSelected }"
      >
        <button
          type="button"
          class="flex items-center justify-center flex-shrink-0 p-0 rounded-md size-6 text-n-slate-11 hover:bg-n-alpha-2 hover:text-n-slate-12"
          :aria-label="t('CRM_CHATBOTS.EDITOR.DUPLICATE')"
          :title="t('CRM_CHATBOTS.EDITOR.DUPLICATE')"
          data-test="node-duplicate"
          @click.stop="editor.duplicate(id)"
        >
          <Icon icon="i-lucide-copy" class="flex-shrink-0 size-3.5" />
        </button>
        <button
          type="button"
          class="flex items-center justify-center flex-shrink-0 p-0 rounded-md size-6 text-n-slate-11 hover:bg-n-alpha-2 hover:text-n-ruby-11"
          :aria-label="t('CRM_CHATBOTS.EDITOR.DELETE_BLOCK')"
          :title="t('CRM_CHATBOTS.EDITOR.DELETE_BLOCK')"
          data-test="node-delete"
          @click.stop="editor.remove(id)"
        >
          <Icon icon="i-lucide-trash-2" class="flex-shrink-0 size-3.5" />
        </button>
      </span>
    </header>
    <p
      v-if="summary"
      class="px-3 mb-2 text-xs break-words text-n-slate-11 line-clamp-3"
    >
      {{ summary }}
    </p>
    <ul
      v-if="problems.length"
      class="flex flex-col gap-0.5 px-3 mb-2 text-xs list-none text-n-ruby-11"
      role="alert"
      data-test="node-problems"
    >
      <li v-for="problem in problems" :key="problem" class="line-clamp-2">
        {{ problem }}
      </li>
    </ul>
    <ul
      v-if="exits.length"
      class="flex flex-col m-0 text-xs list-none border-t border-n-weak"
    >
      <li
        v-for="exit in exits"
        :key="exit.key"
        class="relative flex items-center justify-between min-w-0 gap-2 py-1.5 ps-3 pe-4"
        :title="text.targetLabel(exit)"
        data-test="node-exit"
      >
        <span class="font-medium truncate text-n-slate-12">
          {{ text.exitLabel(block, exit.key) }}
        </span>
        <span v-if="!exit.target" class="truncate text-n-slate-10">
          {{ text.emptyLabel(exit.key) }}
        </span>
        <Handle
          :id="exit.key"
          type="source"
          :position="Position.Right"
          class="chatbot-handle"
          :class="{ 'chatbot-handle--empty': !exit.target }"
        />
      </li>
    </ul>
  </article>
</template>
