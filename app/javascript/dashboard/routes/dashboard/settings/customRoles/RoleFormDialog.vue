<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter, useStore } from 'dashboard/composables/store';

import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import RadioCard from 'dashboard/components-next/radioCard/RadioCard.vue';
import {
  CONTACT_ACTIONS,
  CONVERSATION_ACTIONS,
  CONVERSATION_LEVELS,
  DESCRIPTION_LIMIT,
  NAME_LIMIT,
  ROLE_TEMPLATES,
  needsContactList,
  setConversationLevel,
  togglePermission,
} from './roleOptions';

const store = useStore();
const { t } = useI18n();

const dialogRef = ref(null);
const roleId = ref(null);
const peopleCount = ref(0);
const name = ref('');
const description = ref('');
const permissions = ref([]);
const showNameError = ref(false);
const templateKey = ref('');

const uiFlags = useMapGetter('customRole/getUIFlags');

const isEditing = computed(() => roleId.value !== null);
const isSaving = computed(
  () => uiFlags.value.creatingItem || uiFlags.value.updatingItem
);
const mode = computed(() => (isEditing.value ? 'EDIT' : 'ADD'));

const nameError = computed(() => {
  if (name.value.trim().length > NAME_LIMIT) {
    return t('CUSTOM_ROLE.FORM.NAME.TOO_LONG', { limit: NAME_LIMIT });
  }
  return showNameError.value && !name.value.trim()
    ? t('CUSTOM_ROLE.FORM.NAME.ERROR')
    : '';
});
const descriptionError = computed(() =>
  description.value.trim().length > DESCRIPTION_LIMIT
    ? t('CUSTOM_ROLE.FORM.DESCRIPTION.TOO_LONG', { limit: DESCRIPTION_LIMIT })
    : ''
);

const actionGroups = [
  { key: 'CONVERSATIONS', actions: CONVERSATION_ACTIONS },
  { key: 'CONTACTS', actions: CONTACT_ACTIONS },
];

const permissionText = permission =>
  t(`CUSTOM_ROLE.PERMISSIONS.${permission.toUpperCase()}`);
const permissionHint = permission =>
  t(`CUSTOM_ROLE.HINTS.${permission.toUpperCase()}`);

// role: the one to edit or, without an id, the start of a new one.
const open = (role = {}) => {
  roleId.value = role.id ?? null;
  peopleCount.value = role.id ? role.people_count || 0 : 0;
  name.value = role.name || '';
  description.value = role.description || '';
  permissions.value = [...(role.permissions || ROLE_TEMPLATES[0].permissions)];
  templateKey.value = '';
  showNameError.value = false;
  dialogRef.value?.open();
};

const templateName = key => t(`CUSTOM_ROLE.TEMPLATES.${key}.NAME`);

const applyTemplate = template => {
  // A name the admin typed stays; the one of another template gives way.
  const typedName =
    name.value.trim() && name.value !== templateName(templateKey.value);
  if (!typedName) {
    name.value = templateName(template.key);
    description.value = t(`CUSTOM_ROLE.TEMPLATES.${template.key}.DESCRIPTION`);
  }
  permissions.value = [...template.permissions];
  templateKey.value = template.key;
};

const save = async () => {
  showNameError.value = true;
  if (nameError.value || descriptionError.value) return;

  const role = {
    name: name.value.trim(),
    description: description.value.trim(),
    permissions: permissions.value,
  };
  try {
    await (isEditing.value
      ? store.dispatch('customRole/updateCustomRole', {
          id: roleId.value,
          ...role,
        })
      : store.dispatch('customRole/createCustomRole', role));
    useAlert(t(`CUSTOM_ROLE.${mode.value}.SUCCESS_MESSAGE`));
    dialogRef.value?.close();
    // The number of people of each role comes only with the list.
    store.dispatch('customRole/getCustomRole');
  } catch (error) {
    useAlert(error?.message || t('CUSTOM_ROLE.FORM.ERROR_MESSAGE'));
  }
};

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialogRef"
    width="2xl"
    overflow-y-auto
    :title="t(`CUSTOM_ROLE.${mode}.TITLE`)"
    :description="t('CUSTOM_ROLE.FORM.INTRO')"
    :confirm-button-label="t(`CUSTOM_ROLE.${mode}.SUBMIT`)"
    :is-loading="isSaving"
    @confirm="save"
  >
    <div class="flex flex-col gap-6">
      <div
        v-if="!isEditing"
        class="flex flex-col gap-2"
        data-testid="role-templates"
      >
        <span class="text-heading-3 text-n-slate-12">
          {{ t('CUSTOM_ROLE.TEMPLATES.TITLE') }}
        </span>
        <div class="flex flex-wrap gap-2">
          <Button
            v-for="template in ROLE_TEMPLATES"
            :key="template.key"
            type="button"
            size="sm"
            variant="faded"
            :color="templateKey === template.key ? 'blue' : 'slate'"
            :label="templateName(template.key)"
            @click="applyTemplate(template)"
          />
        </div>
      </div>

      <p
        v-if="peopleCount"
        class="mb-0 rounded-lg bg-n-amber-2 px-3 py-2 text-body-main text-n-amber-11"
      >
        {{ t('CUSTOM_ROLE.EDIT.IN_USE', { n: peopleCount }) }}
      </p>

      <Input
        id="role-name"
        v-model="name"
        :label="t('CUSTOM_ROLE.FORM.NAME.LABEL')"
        :placeholder="t('CUSTOM_ROLE.FORM.NAME.PLACEHOLDER')"
        :message="nameError"
        :message-type="nameError ? 'error' : 'info'"
        autofocus
      />
      <Input
        id="role-description"
        v-model="description"
        :label="t('CUSTOM_ROLE.FORM.DESCRIPTION.LABEL')"
        :placeholder="t('CUSTOM_ROLE.FORM.DESCRIPTION.PLACEHOLDER')"
        :message="descriptionError"
        :message-type="descriptionError ? 'error' : 'info'"
      />

      <fieldset class="flex flex-col gap-3">
        <legend class="mb-3 text-heading-3 text-n-slate-12">
          {{ t('CUSTOM_ROLE.FORM.LEVEL') }}
        </legend>
        <RadioCard
          v-for="level in CONVERSATION_LEVELS"
          :id="level"
          :key="level"
          name="conversation-level"
          :label="permissionText(level)"
          :description="permissionHint(level)"
          :is-active="permissions.includes(level)"
          @select="permissions = setConversationLevel(permissions, $event)"
        />
      </fieldset>

      <fieldset
        v-for="group in actionGroups"
        :key="group.key"
        class="flex flex-col gap-3"
      >
        <legend class="mb-3 text-heading-3 text-n-slate-12">
          {{ t(`CUSTOM_ROLE.FORM.${group.key}`) }}
        </legend>
        <label
          v-for="action in group.actions"
          :key="action"
          class="flex items-start gap-3"
          :class="
            needsContactList(action, permissions)
              ? 'cursor-not-allowed opacity-50'
              : 'cursor-pointer'
          "
        >
          <Checkbox
            class="mt-0.5 shrink-0"
            :model-value="permissions.includes(action)"
            :disabled="needsContactList(action, permissions)"
            :data-testid="`permission-${action}`"
            @update:model-value="
              permissions = togglePermission(permissions, action)
            "
          />
          <span class="flex min-w-0 flex-col gap-0.5">
            <span class="text-body-main text-n-slate-12">
              {{ permissionText(action) }}
            </span>
            <span class="text-body-main text-n-slate-11">
              {{ permissionHint(action) }}
            </span>
          </span>
        </label>
      </fieldset>

      <p class="mb-0 rounded-lg bg-n-alpha-2 px-3 py-2 text-n-slate-11">
        {{ t('CUSTOM_ROLE.OTHER_AREAS') }}
      </p>
    </div>
  </Dialog>
</template>
