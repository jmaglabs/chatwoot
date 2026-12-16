<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import Button from 'dashboard/components-next/button/Button.vue';
import ChannelIcon from 'dashboard/components-next/icon/ChannelIcon.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import { apiErrorMessage } from '../../composables/useFunnelBoard';

// Inboxes linked to the funnel (used by the "create tasks" automation).
const props = defineProps({
  funnel: { type: Object, required: true },
});

const emit = defineEmits(['updated']);

const { t } = useI18n();
const allInboxes = useMapGetter('inboxes/getInboxes');

const selected = ref([]);
const isSaving = ref(false);

const inboxes = computed(() =>
  [...allInboxes.value].sort((first, second) =>
    (first.name || '').localeCompare(second.name || '', undefined, {
      sensitivity: 'base',
    })
  )
);

watch(
  () => props.funnel.inbox_ids,
  inboxIds => {
    selected.value = [...(inboxIds || [])];
  },
  { immediate: true }
);

const isChecked = inboxId => selected.value.includes(inboxId);

const toggle = (inboxId, checked) => {
  selected.value = checked
    ? [...selected.value, inboxId]
    : selected.value.filter(id => id !== inboxId);
};

const onSave = async () => {
  isSaving.value = true;
  const inboxIds = selected.value.filter(id =>
    inboxes.value.some(inbox => inbox.id === id)
  );
  try {
    await CrmFunnelsAPI.updateInboxes(props.funnel.id, inboxIds);
    emit('updated', { ...props.funnel, inbox_ids: inboxIds });
    useAlert(t('CRM_FUNNELS.SETTINGS.INBOXES.SAVED'));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_FUNNELS.GENERIC_ERROR')));
  } finally {
    isSaving.value = false;
  }
};
</script>

<template>
  <div class="flex flex-col gap-4">
    <p class="text-sm text-n-slate-11 mb-0">
      {{ t('CRM_FUNNELS.SETTINGS.INBOXES.DESCRIPTION') }}
    </p>
    <p v-if="!inboxes.length" class="text-sm text-n-slate-11 mb-0">
      {{ t('CRM_FUNNELS.SETTINGS.INBOXES.EMPTY') }}
    </p>
    <ul
      v-else
      class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
    >
      <li v-for="inbox in inboxes" :key="inbox.id">
        <label
          class="flex items-center gap-3 px-3 py-2 text-sm cursor-pointer text-n-slate-12"
        >
          <Checkbox
            :model-value="isChecked(inbox.id)"
            :disabled="isSaving"
            @update:model-value="checked => toggle(inbox.id, checked)"
          />
          <ChannelIcon :inbox="inbox" class="flex-shrink-0 size-4" />
          <span class="truncate">{{ inbox.name }}</span>
        </label>
      </li>
    </ul>
    <div>
      <Button
        :label="t('CRM_FUNNELS.SETTINGS.INBOXES.SAVE')"
        type="button"
        :is-loading="isSaving"
        :disabled="isSaving || !inboxes.length"
        @click="onSave"
      />
    </div>
  </div>
</template>
