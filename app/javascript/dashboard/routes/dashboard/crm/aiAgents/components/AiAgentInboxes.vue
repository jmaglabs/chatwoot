<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import ChannelIcon from 'dashboard/components-next/icon/ChannelIcon.vue';
import { channelName } from '../helpers';

// Inboxes where one AI agent answers.
defineProps({
  ids: { type: Array, required: true },
  disabled: { type: Boolean, default: false },
  // Bumped when a change is refused, so the checkbox redraws.
  revision: { type: Number, default: 0 },
});
const emit = defineEmits(['toggle']);

const { t } = useI18n();
const allInboxes = useMapGetter('inboxes/getInboxes');

const inboxes = computed(() =>
  [...(allInboxes.value || [])].sort((first, second) =>
    (first.name || '').localeCompare(second.name || '', undefined, {
      sensitivity: 'base',
    })
  )
);
</script>

<template>
  <section class="flex flex-col gap-2">
    <h2 class="mb-0 text-sm font-medium text-n-slate-12">
      {{ t('CRM_AI_AGENTS.FORM.INBOXES') }}
    </h2>
    <p class="mb-0 text-xs text-n-slate-11">
      {{ t('CRM_AI_AGENTS.FORM.INBOXES_HELP') }}
    </p>
    <p v-if="!inboxes.length" class="mb-0 text-sm text-n-slate-11">
      {{ t('CRM_AI_AGENTS.FORM.NO_INBOXES') }}
    </p>
    <ul
      v-else
      class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
    >
      <li v-for="inbox in inboxes" :key="`${inbox.id}-${revision}`">
        <label
          data-testid="ai-agent-inbox"
          class="flex items-center gap-3 px-3 py-2 text-sm cursor-pointer text-n-slate-12"
        >
          <Checkbox
            :model-value="ids.includes(inbox.id)"
            :disabled="disabled"
            @update:model-value="checked => emit('toggle', inbox.id, checked)"
          />
          <ChannelIcon :inbox="inbox" class="flex-shrink-0 size-4" />
          <span class="min-w-0 break-words">{{ inbox.name }}</span>
          <span class="text-xs shrink-0 ms-auto text-n-slate-11">
            {{ channelName(inbox.channel_type) }}
          </span>
        </label>
      </li>
    </ul>
  </section>
</template>
