<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import { apiErrorMessage } from '../../composables/useFunnelBoard';
import { agentName, sortByName } from '../../helpers/funnels';

// Agents who can see the funnel. Administrators always can, so only agents
// are listed.
const props = defineProps({
  funnel: { type: Object, required: true },
});

const emit = defineEmits(['updated']);

const { t } = useI18n();
const store = useStore();
const allAgents = useMapGetter('agents/getAgents');

const selected = ref([]);
const isSaving = ref(false);

const agents = computed(() =>
  sortByName(allAgents.value.filter(agent => agent.role !== 'administrator'))
);

const adminIds = computed(
  () =>
    new Set(
      allAgents.value
        .filter(agent => agent.role === 'administrator')
        .map(agent => agent.id)
    )
);

watch(
  () => props.funnel.member_ids,
  memberIds => {
    selected.value = [...(memberIds || [])];
  },
  { immediate: true }
);

const isChecked = agentId => selected.value.includes(agentId);

const toggle = (agentId, checked) => {
  selected.value = checked
    ? [...selected.value, agentId]
    : selected.value.filter(id => id !== agentId);
};

const onSave = async () => {
  isSaving.value = true;
  // Administrators already in the list stay there.
  const userIds = selected.value.filter(
    id => agents.value.some(agent => agent.id === id) || adminIds.value.has(id)
  );
  try {
    await CrmFunnelsAPI.updateMembers(props.funnel.id, userIds);
    emit('updated', { ...props.funnel, member_ids: userIds });
    useAlert(t('CRM_FUNNELS.SETTINGS.MEMBERS.SAVED'));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_FUNNELS.GENERIC_ERROR')));
  } finally {
    isSaving.value = false;
  }
};

onMounted(() => {
  store.dispatch('agents/get');
});
</script>

<template>
  <div class="flex flex-col gap-4">
    <p class="text-sm text-n-slate-11 mb-0">
      {{ t('CRM_FUNNELS.SETTINGS.MEMBERS.DESCRIPTION') }}
    </p>
    <p v-if="!agents.length" class="text-sm text-n-slate-11 mb-0">
      {{ t('CRM_FUNNELS.SETTINGS.MEMBERS.EMPTY') }}
    </p>
    <ul
      v-else
      class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
    >
      <li v-for="agent in agents" :key="agent.id">
        <label
          class="flex items-center gap-3 px-3 py-2 text-sm cursor-pointer text-n-slate-12"
        >
          <Checkbox
            :model-value="isChecked(agent.id)"
            :disabled="isSaving"
            @update:model-value="checked => toggle(agent.id, checked)"
          />
          <Avatar
            :name="agentName(agent)"
            :src="agent.thumbnail || ''"
            :size="24"
            rounded-full
          />
          <span class="flex flex-col min-w-0">
            <span class="truncate">{{ agentName(agent) }}</span>
            <span v-if="agent.email" class="text-xs truncate text-n-slate-11">
              {{ agent.email }}
            </span>
          </span>
        </label>
      </li>
    </ul>
    <div>
      <Button
        :label="t('CRM_FUNNELS.SETTINGS.MEMBERS.SAVE')"
        type="button"
        :is-loading="isSaving"
        :disabled="isSaving || !agents.length"
        @click="onSave"
      />
    </div>
  </div>
</template>
