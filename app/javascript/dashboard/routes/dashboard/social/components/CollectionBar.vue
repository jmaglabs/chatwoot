<script setup>
// The collections of the library: choose one, create, rename and delete.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import SocialCollectionsAPI from 'dashboard/api/socialCollections';

import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import ListingTabs from 'dashboard/components-next/listing/ListingTabs.vue';
import RowMenu from 'dashboard/components-next/listing/RowMenu.vue';
import { errorText } from '../../instagramComments/errors';

const props = defineProps({
  collections: { type: Array, required: true },
});
const emit = defineEmits(['changed']);
const collectionId = defineModel({ type: String, required: true }); // '' = all

const { t } = useI18n();

const nameDialog = ref(null);
const deleteDialog = ref(null);
const editedId = ref(null); // null: a new one
const name = ref('');
const isBusy = ref(false);

const chosen = computed(() =>
  props.collections.find(({ id }) => String(id) === collectionId.value)
);
const tabs = computed(() => [
  { value: '', label: t('SOCIAL_MEDIA.LIBRARY.COLLECTIONS.ALL') },
  ...props.collections.map(collection => ({
    value: String(collection.id),
    label: collection.name,
    count: collection.files_count,
  })),
]);
const menu = computed(() => [
  {
    key: 'rename',
    label: t('SOCIAL_MEDIA.LIBRARY.COLLECTIONS.RENAME'),
    icon: 'i-lucide-pencil',
  },
  {
    key: 'delete',
    label: t('SOCIAL_MEDIA.LIBRARY.COLLECTIONS.DELETE'),
    icon: 'i-lucide-trash-2',
    isDanger: true,
  },
]);

const edit = collection => {
  editedId.value = collection?.id ?? null;
  name.value = collection?.name ?? '';
  nameDialog.value.open();
};
const choose = action =>
  action === 'rename' ? edit(chosen.value) : deleteDialog.value.open();

const run = async (request, dialog) => {
  if (isBusy.value) return;
  isBusy.value = true;
  try {
    await request();
    dialog.close();
    emit('changed');
  } catch (error) {
    useAlert(errorText(error, t('SOCIAL_MEDIA.LIBRARY.COLLECTIONS.ERROR')));
  } finally {
    isBusy.value = false;
  }
};
const save = () =>
  name.value.trim() &&
  run(async () => {
    const values = { name: name.value.trim() };
    if (editedId.value) {
      await SocialCollectionsAPI.update(editedId.value, values);
      return;
    }
    const { data } = await SocialCollectionsAPI.create(values);
    collectionId.value = String(data.payload.id);
  }, nameDialog.value);
const destroy = () =>
  run(async () => {
    await SocialCollectionsAPI.delete(chosen.value.id);
    collectionId.value = '';
  }, deleteDialog.value);
</script>

<template>
  <div class="flex flex-wrap items-center gap-2">
    <ListingTabs
      v-if="collections.length"
      v-model="collectionId"
      :tabs="tabs"
      :label="t('SOCIAL_MEDIA.LIBRARY.COLLECTIONS.LABEL')"
      class="max-w-full"
    />
    <RowMenu
      v-if="chosen"
      :items="menu"
      :label="t('SOCIAL_MEDIA.LIBRARY.COLLECTIONS.MENU', { name: chosen.name })"
      @select="choose"
    />
    <Button
      type="button"
      size="sm"
      variant="ghost"
      color="slate"
      icon="i-lucide-folder-plus"
      :label="t('SOCIAL_MEDIA.LIBRARY.COLLECTIONS.NEW')"
      data-testid="new-collection"
      @click="edit()"
    />

    <Dialog
      ref="nameDialog"
      width="md"
      :title="
        editedId
          ? t('SOCIAL_MEDIA.LIBRARY.COLLECTIONS.RENAME')
          : t('SOCIAL_MEDIA.LIBRARY.COLLECTIONS.NEW')
      "
      :confirm-button-label="t('SOCIAL_MEDIA.LIBRARY.COLLECTIONS.SAVE')"
      :is-loading="isBusy"
      :disable-confirm-button="!name.trim()"
      @confirm="save"
    >
      <Input
        v-model="name"
        autofocus
        maxlength="100"
        :label="t('SOCIAL_MEDIA.LIBRARY.COLLECTIONS.NAME')"
        :placeholder="t('SOCIAL_MEDIA.LIBRARY.COLLECTIONS.NAME_PLACEHOLDER')"
      />
    </Dialog>
    <Dialog
      ref="deleteDialog"
      type="alert"
      width="md"
      :title="
        t('SOCIAL_MEDIA.LIBRARY.COLLECTIONS.DELETE_TITLE', {
          name: chosen?.name,
        })
      "
      :description="t('SOCIAL_MEDIA.LIBRARY.COLLECTIONS.DELETE_HINT')"
      :confirm-button-label="t('SOCIAL_MEDIA.LIBRARY.COLLECTIONS.DELETE')"
      :is-loading="isBusy"
      @confirm="destroy"
    />
  </div>
</template>
