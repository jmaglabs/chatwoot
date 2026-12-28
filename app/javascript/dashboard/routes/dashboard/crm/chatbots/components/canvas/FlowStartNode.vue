<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import FlowStartBox from '../../../flowBoard/FlowStartBox.vue';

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
const problems = computed(() =>
  triggers.value.length ? [] : [t('CRM_CHATBOTS.CANVAS.NO_TRIGGER')]
);
</script>

<template>
  <FlowStartBox
    :title="t('CRM_CHATBOTS.TRIGGERS.TITLE')"
    :lines="triggers"
    :problems="problems"
    :start-label="t('CRM_CHATBOTS.EDITOR.START_HERE')"
    :has-start="data.hasStart"
    :is-selected="data.isSelected"
  />
</template>
