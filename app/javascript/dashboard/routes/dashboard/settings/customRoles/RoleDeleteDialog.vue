<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter, useStore } from 'dashboard/composables/store';

import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Select from 'dashboard/components-next/select/Select.vue';

const FIXED_AGENT = 'agent';

const store = useStore();
const { t } = useI18n();

const dialogRef = ref(null);
const openedRole = ref({});
const replacementRole = ref(FIXED_AGENT);

const uiFlags = useMapGetter('customRole/getUIFlags');
const customRoles = useMapGetter('customRole/getCustomRoles');

// Follows the list, so the dialog asks for a destination as soon as someone has the role.
const role = computed(
  () =>
    customRoles.value.find(({ id }) => id === openedRole.value.id) ||
    openedRole.value
);
const peopleCount = computed(() => role.value.people_count || 0);
const replacements = computed(() => [
  { value: FIXED_AGENT, label: t('CUSTOM_ROLE.FIXED.AGENT.NAME') },
  ...customRoles.value
    .filter(({ id }) => id !== role.value.id)
    .map(({ id, name }) => ({ value: id, label: name })),
]);

const open = roleToDelete => {
  openedRole.value = roleToDelete;
  replacementRole.value = FIXED_AGENT;
  dialogRef.value?.open();
};

const deleteRole = async () => {
  try {
    await store.dispatch('customRole/deleteCustomRole', {
      id: role.value.id,
      replacementRole: peopleCount.value ? replacementRole.value : undefined,
    });
    useAlert(t('CUSTOM_ROLE.DELETE.SUCCESS_MESSAGE'));
    dialogRef.value?.close();
  } catch (error) {
    useAlert(error?.message || t('CUSTOM_ROLE.DELETE.ERROR_MESSAGE'));
  }
  store.dispatch('customRole/getCustomRole');
};

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialogRef"
    type="alert"
    :title="t('CUSTOM_ROLE.DELETE.TITLE', { name: role.name })"
    :description="t('CUSTOM_ROLE.DELETE.MESSAGE', { n: peopleCount })"
    :confirm-button-label="t('CUSTOM_ROLE.DELETE.SUBMIT')"
    :is-loading="uiFlags.deletingItem"
    @confirm="deleteRole"
  >
    <label
      v-if="peopleCount"
      for="replacement-role"
      class="flex flex-col gap-2"
    >
      <span class="text-body-main text-n-slate-12">
        {{ t('CUSTOM_ROLE.DELETE.MOVE_TO') }}
      </span>
      <Select
        id="replacement-role"
        v-model="replacementRole"
        :options="replacements"
      />
    </label>
  </Dialog>
</template>
