<script setup>
import { computed, inject } from 'vue';
import { useI18n } from 'vue-i18n';
import FlowBlockBox from '../../../flowBoard/FlowBlockBox.vue';
import { STEP_ICONS } from '../../helpers/constants';

// One step of the follow-up on the board, with its texts.
const props = defineProps({
  id: { type: String, required: true },
  data: { type: Object, required: true },
});
// Vue Flow also passes the state of the node; it is not for the page.
defineOptions({ inheritAttrs: false });
const { t } = useI18n();
const builder = inject('followupBuilder');

const view = computed(() => builder.viewOf(props.data.step));
const badges = computed(() =>
  view.value.isStart
    ? [
        {
          label: t('CRM_FOLLOWUPS.BUILDER.START_HERE'),
          class: 'bg-n-teal-3 text-n-teal-11',
        },
      ]
    : []
);
</script>

<template>
  <FlowBlockBox
    :id="id"
    :icon="STEP_ICONS[data.step.type] || 'i-lucide-circle'"
    :title="view.title"
    :badges="badges"
    :summary="view.summary"
    :warnings="view.warnings"
    :problems="view.problems"
    :exits="view.exits"
    :is-selected="data.isSelected"
    :is-read-only="builder.isReadOnly.value"
    :duplicate-label="t('CRM_FOLLOWUPS.BUILDER.DUPLICATE_STEP')"
    :delete-label="t('CRM_FOLLOWUPS.BUILDER.DELETE_STEP')"
    @duplicate="builder.duplicate(id)"
    @remove="builder.remove(id)"
  />
</template>
