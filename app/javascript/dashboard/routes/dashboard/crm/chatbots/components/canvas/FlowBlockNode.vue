<script setup>
import { computed, inject } from 'vue';
import { useI18n } from 'vue-i18n';
import FlowBlockBox from '../../../flowBoard/FlowBlockBox.vue';
import { BLOCK_ICONS } from '../../helpers/constants';
import { blockExits } from '../../helpers/flow';
import { useBlockText } from '../../composables/useBlockText';

// One block of the chatbot on the board, with its texts.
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
const title = computed(
  () => `${props.data.number}. ${t(`CRM_CHATBOTS.BLOCKS.${block.value.type}`)}`
);
const exits = computed(() =>
  blockExits(block.value).map(exit => ({
    ...exit,
    label: text.exitLabel(block.value, exit.key),
    emptyLabel: text.emptyLabel(exit.key),
    title: text.targetLabel(exit),
  }))
);
const badges = computed(() =>
  [
    props.data.isStart && {
      label: t('CRM_CHATBOTS.EDITOR.START_HERE'),
      class: 'bg-n-teal-3 text-n-teal-11',
    },
    props.data.isCurrent && {
      label: t('CRM_CHATBOTS.TEST.HERE'),
      class: 'bg-n-blue-3 text-n-blue-11',
    },
  ].filter(Boolean)
);
</script>

<template>
  <FlowBlockBox
    :id="id"
    :icon="BLOCK_ICONS[block.type]"
    :title="title"
    :badges="badges"
    :summary="text.summary(block)"
    :problems="editor.errors.value[id]"
    :exits="exits"
    :is-selected="data.isSelected"
    :is-current="data.isCurrent"
    :duplicate-label="t('CRM_CHATBOTS.EDITOR.DUPLICATE')"
    :delete-label="t('CRM_CHATBOTS.EDITOR.DELETE_BLOCK')"
    @duplicate="editor.duplicate(id)"
    @remove="editor.remove(id)"
  />
</template>
