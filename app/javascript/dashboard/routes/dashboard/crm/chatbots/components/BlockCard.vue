<script setup>
import { computed, inject } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import { BLOCK_ICONS } from '../helpers/constants';
import { visibleExits } from '../helpers/flow';

// One block of the flow: number, kind, a short summary, where each exit goes
// and its problems. Clicking it opens its form on the side.
const props = defineProps({
  block: { type: Object, required: true },
  isStart: { type: Boolean, default: false },
  isSelected: { type: Boolean, default: false },
  isCurrent: { type: Boolean, default: false },
  isFirst: { type: Boolean, default: false },
  isLast: { type: Boolean, default: false },
});
const emit = defineEmits([
  'edit',
  'moveUp',
  'moveDown',
  'duplicate',
  'remove',
  'setStart',
]);
const { t } = useI18n();
const editor = inject('chatbotEditor');

const problems = computed(() => editor.errors.value[props.block.id] || []);
const number = computed(() => editor.position(props.block.id));

const nameOf = (list, id) =>
  list.find(item => String(item.id) === String(id))?.name || '';

const summary = computed(() => {
  const { block } = props;
  switch (block.type) {
    case 'menu':
      return [block.text, (block.options || []).map(o => o.title).join(' · ')]
        .filter(Boolean)
        .join(' — ');
    case 'message':
      return [block.media?.name, block.text].filter(Boolean).join(' · ');
    case 'question':
      return block.text;
    case 'condition':
      return t(
        'CRM_CHATBOTS.SUMMARY.RULES',
        { count: (block.rules || []).length },
        (block.rules || []).length
      );
    case 'action':
      return (block.actions || [])
        .map(action => t(`CRM_CHATBOTS.ACTION_TYPES.${action.type}`))
        .join(' · ');
    case 'wait':
      return t(
        `CRM_CHATBOTS.SUMMARY.WAIT.${block.unit || 'hours'}`,
        { count: block.amount || 0 },
        block.amount || 0
      );
    case 'chatbot':
      return nameOf(editor.lookups.chatbots.value, block.chatbot_id);
    case 'team':
      return [
        nameOf(editor.lookups.teams.value, block.team_id),
        nameOf(editor.lookups.agents.value, block.user_id),
        block.text,
      ]
        .filter(Boolean)
        .join(' · ');
    default:
      return block.text;
  }
});

const exitLabel = key => {
  if (key.startsWith('option:')) {
    const index = Number(key.split(':')[1]);
    const title = props.block.options?.[index]?.title;
    return title || t('CRM_CHATBOTS.EXITS.OPTION', { number: index + 1 });
  }
  if (props.block.type === 'condition' && key === 'next') {
    return t('CRM_CHATBOTS.EXITS.yes');
  }
  return t(`CRM_CHATBOTS.EXITS.${key}`);
};

const targetLabel = exit => {
  if (exit.target) return editor.blockName(exit.target);
  return t(
    exit.key === 'timeout_next'
      ? 'CRM_CHATBOTS.EXITS.EMPTY_TIMEOUT'
      : 'CRM_CHATBOTS.EXITS.EMPTY'
  );
};

const exits = computed(() => visibleExits(props.block));

const cardClass = computed(() => {
  if (problems.value.length) return 'border-n-ruby-8';
  if (props.isSelected) return 'border-n-blue-9';
  if (props.isCurrent) return 'border-n-teal-9';
  return 'border-n-weak';
});
</script>

<template>
  <article
    class="flex flex-col w-full border rounded-xl bg-n-solid-1"
    :class="cardClass"
    :data-block="block.id"
    data-test="block-card"
  >
    <button
      type="button"
      class="flex items-start w-full gap-3 p-3 rounded-t-xl text-start hover:bg-n-alpha-1"
      @click="emit('edit')"
    >
      <span
        class="flex items-center justify-center flex-shrink-0 rounded-lg size-7 bg-n-alpha-2 text-n-slate-12"
      >
        <Icon :icon="BLOCK_ICONS[block.type]" class="size-4" />
      </span>
      <span class="flex flex-col flex-1 min-w-0 gap-0.5">
        <span
          class="flex flex-wrap items-center gap-2 text-sm font-medium text-n-slate-12"
        >
          {{ number }}. {{ t(`CRM_CHATBOTS.BLOCKS.${block.type}`) }}
          <span
            v-if="isStart"
            class="px-2 py-0.5 text-xs font-normal rounded-full bg-n-teal-3 text-n-teal-11"
            data-test="start-badge"
          >
            {{ t('CRM_CHATBOTS.EDITOR.START_HERE') }}
          </span>
          <span
            v-if="isCurrent"
            class="px-2 py-0.5 text-xs font-normal rounded-full bg-n-blue-3 text-n-blue-11"
          >
            {{ t('CRM_CHATBOTS.TEST.HERE') }}
          </span>
        </span>
        <span
          v-if="summary"
          class="text-xs break-words text-n-slate-11 line-clamp-2"
        >
          {{ summary }}
        </span>
      </span>
    </button>
    <ul
      v-if="exits.length"
      class="flex flex-col gap-1 px-3 pb-2 m-0 text-xs list-none text-n-slate-11"
    >
      <li
        v-for="exit in exits"
        :key="exit.key"
        class="flex items-center min-w-0 gap-1"
        data-test="block-exit"
      >
        <span class="truncate">{{ exitLabel(exit.key) }}</span>
        <Icon
          icon="i-lucide-arrow-right"
          class="flex-shrink-0 size-3 rtl:rotate-180"
        />
        <span
          class="truncate"
          :class="exit.target ? 'text-n-slate-12' : 'text-n-slate-10'"
        >
          {{ targetLabel(exit) }}
        </span>
      </li>
    </ul>
    <ul
      v-if="problems.length"
      class="flex flex-col gap-1 px-3 pb-2 m-0 text-xs list-none text-n-ruby-11"
      role="alert"
      data-test="block-problems"
    >
      <li v-for="problem in problems" :key="problem">{{ problem }}</li>
    </ul>
    <div class="flex flex-wrap justify-end gap-0.5 px-2 pb-2">
      <Button
        v-if="!isStart"
        :label="t('CRM_CHATBOTS.EDITOR.SET_START')"
        size="xs"
        color="slate"
        variant="ghost"
        type="button"
        data-test="set-start"
        @click="emit('setStart')"
      />
      <Button
        icon="i-lucide-arrow-up"
        size="xs"
        color="slate"
        variant="ghost"
        type="button"
        :disabled="isFirst"
        :aria-label="t('CRM_CHATBOTS.EDITOR.MOVE_UP')"
        :title="t('CRM_CHATBOTS.EDITOR.MOVE_UP')"
        @click="emit('moveUp')"
      />
      <Button
        icon="i-lucide-arrow-down"
        size="xs"
        color="slate"
        variant="ghost"
        type="button"
        :disabled="isLast"
        :aria-label="t('CRM_CHATBOTS.EDITOR.MOVE_DOWN')"
        :title="t('CRM_CHATBOTS.EDITOR.MOVE_DOWN')"
        @click="emit('moveDown')"
      />
      <Button
        icon="i-lucide-copy"
        size="xs"
        color="slate"
        variant="ghost"
        type="button"
        :aria-label="t('CRM_CHATBOTS.EDITOR.DUPLICATE')"
        :title="t('CRM_CHATBOTS.EDITOR.DUPLICATE')"
        data-test="duplicate-block"
        @click="emit('duplicate')"
      />
      <Button
        icon="i-lucide-trash-2"
        size="xs"
        color="slate"
        variant="ghost"
        type="button"
        :aria-label="t('CRM_CHATBOTS.EDITOR.DELETE_BLOCK')"
        :title="t('CRM_CHATBOTS.EDITOR.DELETE_BLOCK')"
        data-test="delete-block"
        @click="emit('remove')"
      />
    </div>
  </article>
</template>
