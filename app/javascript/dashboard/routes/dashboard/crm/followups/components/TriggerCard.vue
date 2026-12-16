<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import { TRIGGER_ICONS } from '../helpers/constants';

// Top card of the flow: when it starts. Clicking opens the trigger settings.
const props = defineProps({
  triggerType: { type: String, default: '' },
  triggerConfig: { type: Object, default: () => ({}) },
  stopOnReply: { type: Boolean, default: true },
  funnels: { type: Array, default: () => [] },
  leadSources: { type: Array, default: () => [] },
  error: { type: String, default: '' },
  isSelected: { type: Boolean, default: false },
});

const emit = defineEmits(['edit']);

const { t } = useI18n();

const config = computed(() => props.triggerConfig || {});

const stageName = computed(() => {
  const funnel = props.funnels.find(
    item => String(item.id) === String(config.value.funnel_id)
  );
  const stage = funnel?.stages?.find(
    item => String(item.id) === String(config.value.stage_id)
  );
  return stage ? `${funnel.name} · ${stage.name}` : '';
});

const summary = computed(() => {
  const type = props.triggerType;
  if (type === 'silence') {
    const hours = Number(config.value.silence_hours);
    if (!hours) return '';
    return t('CRM_FOLLOWUPS.TRIGGER.SUMMARY.silence', { count: hours }, hours);
  }
  if (type === 'stage_entered') {
    return stageName.value
      ? t('CRM_FOLLOWUPS.TRIGGER.SUMMARY.stage_entered', {
          stage: stageName.value,
        })
      : '';
  }
  if (type === 'lead_received') {
    const source = props.leadSources.find(
      item => String(item.id) === String(config.value.lead_source_id)
    );
    return source
      ? t('CRM_FOLLOWUPS.TRIGGER.SUMMARY.lead_source', { name: source.name })
      : t('CRM_FOLLOWUPS.TRIGGER.SUMMARY.lead_received');
  }
  return type ? t(`CRM_FOLLOWUPS.TRIGGER.SUMMARY.${type}`) : '';
});

const cardClass = computed(() => {
  if (props.isSelected) return 'border-n-brand ring-1 ring-n-brand';
  if (props.error) return 'border-n-ruby-8';
  return 'border-n-weak';
});
</script>

<template>
  <article
    class="flex flex-col border w-80 rounded-xl bg-n-solid-1"
    :class="cardClass"
  >
    <button
      type="button"
      class="flex items-start w-full gap-3 p-3 rounded-xl text-start hover:bg-n-alpha-1"
      :aria-label="t('CRM_FOLLOWUPS.TRIGGER.EDIT')"
      data-test="trigger-card"
      @click="emit('edit')"
    >
      <span
        class="flex items-center justify-center flex-shrink-0 rounded-lg size-7 bg-n-alpha-2 text-n-slate-12"
      >
        <Icon
          :icon="TRIGGER_ICONS[triggerType] || 'i-lucide-play'"
          class="size-4"
        />
      </span>
      <span class="flex flex-col min-w-0 gap-0.5">
        <span class="text-xs text-n-slate-11">
          {{ t('CRM_FOLLOWUPS.TRIGGER.STARTS_WHEN') }}
        </span>
        <span v-if="triggerType" class="text-sm font-medium text-n-slate-12">
          {{ t(`CRM_FOLLOWUPS.TRIGGERS.${triggerType}`) }}
        </span>
        <span v-if="summary" class="text-xs text-n-slate-11">
          {{ summary }}
        </span>
        <span v-if="!triggerType || !summary" class="text-xs text-n-amber-11">
          {{ t('CRM_FOLLOWUPS.BUILDER.INCOMPLETE') }}
        </span>
        <span v-if="triggerType" class="text-xs text-n-slate-11">
          {{
            stopOnReply
              ? t('CRM_FOLLOWUPS.TRIGGER.STOPS_ON_REPLY')
              : t('CRM_FOLLOWUPS.TRIGGER.KEEPS_ON_REPLY')
          }}
        </span>
      </span>
    </button>
    <p v-if="error" role="alert" class="px-3 pb-3 mb-0 text-xs text-n-ruby-11">
      {{ error }}
    </p>
  </article>
</template>
