<script setup>
import { computed, onActivated, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';

import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import TwilioVoiceMenusAPI from 'dashboard/api/twilioVoiceMenus';
import Button from 'dashboard/components-next/button/Button.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import SettingsLayout from '../SettingsLayout.vue';
import FlowActionDialog from '../whatsappFlows/components/FlowActionDialog.vue';
import MenuRow from './MenuRow.vue';

// Configurações > Canais > Menus de atendimento. The list only lists: creating and editing open their own screen.
const router = useRouter();
const { accountScopedRoute } = useAccount();
const { t } = useI18n();

const menus = ref([]);
const isLoading = ref(false);
const loadError = ref(false);
const pendingDelete = ref(null);
const isDeleting = ref(false);
const deleteDialog = ref(null);

const load = async () => {
  isLoading.value = !menus.value.length;
  loadError.value = false;
  try {
    const { data } = await TwilioVoiceMenusAPI.get();
    menus.value = data.payload || [];
  } catch {
    loadError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const inboxNames = menu =>
  (menu.inboxes || [])
    .map(inbox =>
      inbox.after_hours
        ? t('CALL_MENUS.PAGE.AFTER_HOURS_TAG', { name: inbox.name })
        : inbox.name
    )
    .join(', ');

const openNew = () =>
  router.push(accountScopedRoute('settings_call_menus_new'));
const openEdit = menu =>
  router.push(
    accountScopedRoute('settings_call_menus_edit', { menuId: menu.id })
  );

const duplicate = async menu => {
  try {
    await TwilioVoiceMenusAPI.duplicate(menu.id);
    useAlert(t('CALL_MENUS.PAGE.DUPLICATED'));
    await load();
  } catch {
    useAlert(t('CALL_MENUS.PAGE.DUPLICATE_ERROR'));
  }
};

const deleteTexts = computed(() => {
  const menu = pendingDelete.value;
  if (!menu) return { title: '', lines: [], confirm: '' };
  const names = inboxNames(menu);
  return {
    title: t('CALL_MENUS.DELETE.TITLE', { name: menu.name }),
    confirm: t('CALL_MENUS.DELETE.CONFIRM'),
    lines: [
      names
        ? t('CALL_MENUS.DELETE.IN_USE', { inboxes: names })
        : t('CALL_MENUS.DELETE.NOT_IN_USE'),
      t('CALL_MENUS.DELETE.POINTED'),
      t('CALL_MENUS.DELETE.IRREVERSIBLE'),
    ],
  };
});

const askDelete = menu => {
  pendingDelete.value = menu;
  deleteDialog.value?.open();
};

const confirmDelete = async () => {
  const menu = pendingDelete.value;
  if (!menu) return;
  isDeleting.value = true;
  try {
    await TwilioVoiceMenusAPI.delete(menu.id);
    menus.value = menus.value.filter(item => item.id !== menu.id);
    deleteDialog.value?.close();
    useAlert(t('CALL_MENUS.PAGE.DELETED'));
    await load();
  } catch {
    useAlert(t('CALL_MENUS.PAGE.DELETE_ERROR'));
  } finally {
    isDeleting.value = false;
  }
};

const onAction = (action, menu) => {
  if (action === 'edit') openEdit(menu);
  else if (action === 'duplicate') duplicate(menu);
  else if (action === 'delete') askDelete(menu);
};

onActivated(load);
</script>

<template>
  <SettingsLayout
    :is-loading="isLoading"
    :loading-message="t('CALL_MENUS.PAGE.LOADING')"
    :no-records-found="!loadError && !menus.length"
    :no-records-message="t('CALL_MENUS.PAGE.EMPTY')"
  >
    <template #header>
      <BaseSettingsHeader
        :title="t('CALL_MENUS.PAGE.TITLE')"
        :description="t('CALL_MENUS.PAGE.DESCRIPTION')"
      >
        <template #actions>
          <Button
            :label="t('CALL_MENUS.PAGE.NEW')"
            icon="i-lucide-plus"
            size="sm"
            data-test-id="call-menus-new"
            @click="openNew"
          />
        </template>
      </BaseSettingsHeader>
    </template>

    <template #body>
      <p
        v-if="loadError"
        class="py-10 mb-0 text-base text-center text-n-ruby-11"
        role="alert"
        data-test-id="call-menus-error"
      >
        {{ t('CALL_MENUS.PAGE.LOAD_ERROR') }}
      </p>
      <div
        v-else
        class="border-t divide-y divide-n-weak border-n-weak"
        data-test-id="call-menus-list"
      >
        <MenuRow
          v-for="menu in menus"
          :key="menu.id"
          :menu="menu"
          :inbox-names="inboxNames(menu)"
          @open="openEdit(menu)"
          @action="action => onAction(action, menu)"
        />
      </div>
    </template>

    <FlowActionDialog
      ref="deleteDialog"
      :texts="deleteTexts"
      :is-loading="isDeleting"
      @confirm="confirmDelete"
    />
  </SettingsLayout>
</template>
