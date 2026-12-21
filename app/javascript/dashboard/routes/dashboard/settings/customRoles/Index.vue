<script setup>
import { computed, onActivated, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { picoSearch } from '@chatwoot/pico-search';
import {
  usePageCommands,
  recordCommands,
} from 'dashboard/modules/command-bar/composables/usePageCommands';

import Button from 'dashboard/components-next/button/Button.vue';
import Label from 'dashboard/components-next/label/Label.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import SettingsLayout from '../SettingsLayout.vue';
import RoleDeleteDialog from './RoleDeleteDialog.vue';
import RoleFormDialog from './RoleFormDialog.vue';
import { NAME_LIMIT } from './roleOptions';

// The roles every account has. They cannot be changed.
const FIXED_ROLES = ['ADMINISTRATOR', 'AGENT'];

const store = useStore();
const { t } = useI18n();

const formDialogRef = ref(null);
const deleteDialogRef = ref(null);
const searchQuery = ref('');

const customRoles = useMapGetter('customRole/getCustomRoles');
const uiFlags = useMapGetter('customRole/getUIFlags');

const filteredRoles = computed(() => {
  const query = searchQuery.value.trim();
  if (!query) return customRoles.value;
  return picoSearch(customRoles.value, query, [
    { name: 'name', weight: 4 },
    'description',
  ]);
});

const openForm = role => formDialogRef.value?.open(role);
const openNewForm = () => openForm();
const openDelete = role => deleteDialogRef.value?.open(role);

const duplicate = ({ name, description, permissions }) => {
  const suffix = t('CUSTOM_ROLE.DUPLICATE.SUFFIX');
  const base = name.slice(0, NAME_LIMIT - suffix.length - 1);
  openForm({ name: `${base} ${suffix}`, description, permissions });
};

const actions = computed(() => [
  {
    key: 'edit',
    icon: 'i-woot-edit-pen',
    label: t('CUSTOM_ROLE.EDIT.TITLE'),
    run: openForm,
  },
  {
    key: 'duplicate',
    icon: 'i-lucide-copy',
    label: t('CUSTOM_ROLE.DUPLICATE.TITLE'),
    run: duplicate,
  },
  {
    key: 'delete',
    icon: 'i-woot-bin',
    label: t('CUSTOM_ROLE.DELETE.BUTTON'),
    run: openDelete,
  },
]);

// The page is kept alive, and the team may have changed in the meantime.
onActivated(() => {
  store.dispatch('customRole/getCustomRole');
});

usePageCommands(() => [
  { id: 'add_role', title: t('CUSTOM_ROLE.ADD.TITLE'), run: openNewForm },
  ...recordCommands({
    id: 'edit_role',
    title: t('CUSTOM_ROLE.EDIT.TITLE'),
    icon: 'i-lucide-pencil',
    records: customRoles.value,
    label: role => role.name,
    run: openForm,
  }),
  ...recordCommands({
    id: 'delete_role',
    title: t('CUSTOM_ROLE.DELETE.BUTTON'),
    icon: 'i-lucide-trash-2',
    records: customRoles.value,
    label: role => role.name,
    run: openDelete,
  }),
]);
</script>

<template>
  <SettingsLayout
    :is-loading="uiFlags.fetchingList && !customRoles.length"
    :loading-message="t('CUSTOM_ROLE.LOADING')"
  >
    <template #header>
      <BaseSettingsHeader
        v-model:search-query="searchQuery"
        :title="t('CUSTOM_ROLE.HEADER')"
        :description="t('CUSTOM_ROLE.DESCRIPTION')"
        :search-placeholder="t('CUSTOM_ROLE.SEARCH_PLACEHOLDER')"
      >
        <template v-if="customRoles.length" #count>
          <span class="text-body-main text-n-slate-11">
            {{ t('CUSTOM_ROLE.COUNT', { n: customRoles.length }) }}
          </span>
        </template>
        <template #actions>
          <Button
            :label="t('CUSTOM_ROLE.ADD.TITLE')"
            size="sm"
            @click="openNewForm"
          />
        </template>
      </BaseSettingsHeader>
    </template>

    <template #body>
      <ul
        class="m-0 flex list-none flex-col divide-y divide-n-weak border-t border-n-weak"
      >
        <template v-if="!searchQuery.trim()">
          <li
            v-for="key in FIXED_ROLES"
            :key="key"
            class="flex flex-col gap-1 py-4"
          >
            <div class="flex flex-wrap items-center gap-2">
              <span class="text-heading-3 text-n-slate-12">
                {{ t(`CUSTOM_ROLE.FIXED.${key}.NAME`) }}
              </span>
              <Label :label="t('CUSTOM_ROLE.FIXED.BADGE')" compact />
            </div>
            <span class="text-body-main text-n-slate-11">
              {{ t(`CUSTOM_ROLE.FIXED.${key}.DESCRIPTION`) }}
            </span>
          </li>
        </template>

        <li
          v-for="role in filteredRoles"
          :key="role.id"
          class="flex items-start justify-between gap-3 py-4 max-sm:flex-col"
          data-testid="custom-role"
        >
          <div class="flex min-w-0 flex-col gap-2">
            <div class="flex flex-col gap-1">
              <div class="flex flex-wrap items-center gap-x-2 gap-y-1">
                <span class="break-words text-heading-3 text-n-slate-12">
                  {{ role.name }}
                </span>
                <span class="text-body-main text-n-slate-11">
                  {{ t('CUSTOM_ROLE.PEOPLE', { n: role.people_count || 0 }) }}
                </span>
              </div>
              <span
                v-if="role.description"
                class="break-words text-body-main text-n-slate-11"
              >
                {{ role.description }}
              </span>
            </div>
            <div class="flex flex-wrap gap-1.5">
              <Label
                v-for="permission in role.permissions"
                :key="permission"
                compact
                :label="
                  t(`CUSTOM_ROLE.PERMISSIONS.${permission.toUpperCase()}`)
                "
              />
            </div>
          </div>
          <div class="flex shrink-0 gap-3">
            <Button
              v-for="action in actions"
              :key="action.key"
              v-tooltip.top="action.label"
              :icon="action.icon"
              :aria-label="action.label"
              slate
              sm
              :class="{
                'hover:enabled:bg-n-ruby-2 hover:enabled:text-n-ruby-11':
                  action.key === 'delete',
              }"
              :data-testid="`role-${action.key}`"
              @click="action.run(role)"
            />
          </div>
        </li>
      </ul>

      <p
        v-if="!filteredRoles.length"
        class="mb-0 border-t border-n-weak py-10 text-center text-body-main text-n-slate-11"
      >
        {{
          searchQuery.trim()
            ? t('CUSTOM_ROLE.NO_RESULTS')
            : t('CUSTOM_ROLE.EMPTY')
        }}
      </p>
      <p class="mb-0 mt-4 rounded-lg bg-n-alpha-2 px-3 py-2 text-n-slate-11">
        {{ t('CUSTOM_ROLE.OTHER_AREAS') }}
      </p>
    </template>

    <RoleFormDialog ref="formDialogRef" />
    <RoleDeleteDialog ref="deleteDialogRef" />
  </SettingsLayout>
</template>
