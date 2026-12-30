<script setup>
// Chooses files of the library for a post, in the order of the clicks.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';

import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import PaginationFooter from 'dashboard/components-next/pagination/PaginationFooter.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import FileGrid from './FileGrid.vue';
import FileSearch from './FileSearch.vue';
import { useSocialFiles } from '../useSocialFiles';

const props = defineProps({
  max: { type: Number, required: true },
  photosOnly: { type: Boolean, default: false },
});
const emit = defineEmits(['choose']);

const { t } = useI18n();
const {
  files,
  meta,
  collections,
  loadError,
  isPending,
  isFiltered,
  search,
  kind,
  collectionId,
  page,
  load,
} = useSocialFiles({ kind: props.photosOnly ? 'image' : '' });

const dialog = ref(null);
const chosen = ref([]);
const chosenIds = computed(() => chosen.value.map(({ id }) => id));
const collectionOptions = computed(() => [
  { value: '', label: t('SOCIAL_MEDIA.LIBRARY.COLLECTIONS.EVERY') },
  ...collections.value.map(({ id, name }) => ({ value: id, label: name })),
]);

const open = already => {
  chosen.value = [...already];
  load();
  dialog.value.open();
};
const toggle = file => {
  if (chosenIds.value.includes(file.id))
    chosen.value = chosen.value.filter(({ id }) => id !== file.id);
  else if (props.max === 1) chosen.value = [file];
  else if (chosen.value.length < props.max)
    chosen.value = [...chosen.value, file];
};
const confirm = () => {
  emit('choose', chosen.value);
  dialog.value.close();
};

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialog"
    width="3xl"
    overflow-y-auto
    :title="t('SOCIAL_MEDIA.COMPOSE.MEDIA.LIBRARY_TITLE')"
    :description="t('SOCIAL_MEDIA.COMPOSE.MEDIA.LIBRARY_HINT', { max }, max)"
    :confirm-button-label="
      t('SOCIAL_MEDIA.COMPOSE.MEDIA.USE', { count: chosen.length })
    "
    @confirm="confirm"
  >
    <ListingState
      v-if="!meta || loadError"
      :is-loading="isPending"
      :error="loadError"
      @retry="load"
    />
    <div v-else class="flex flex-col gap-4">
      <FileSearch
        v-model:search="search"
        v-model:kind="kind"
        :has-kinds="!photosOnly"
      >
        <Select
          v-if="collections.length"
          v-model="collectionId"
          :options="collectionOptions"
          :aria-label="t('SOCIAL_MEDIA.LIBRARY.COLLECTIONS.LABEL')"
          class="max-w-full [&>select]:max-w-full"
        />
      </FileSearch>
      <div
        v-if="files.length"
        class="relative flex flex-col gap-4"
        :class="{ 'opacity-60': isPending }"
        :aria-busy="isPending"
      >
        <FileGrid :files="files" :chosen-ids="chosenIds" @open="toggle" />
        <PaginationFooter
          v-if="meta.total > meta.per_page"
          v-model:current-page="page"
          class="!px-0 !bg-transparent before:hidden [&>div]:gap-1"
          :total-items="meta.total"
          :items-per-page="meta.per_page"
          current-page-info="SOCIAL_MEDIA.LIBRARY.PAGE_INFO"
        />
      </div>
      <p v-else class="py-10 mb-0 text-sm text-center text-n-slate-11">
        {{
          isFiltered || collectionId
            ? t('SOCIAL_MEDIA.LIBRARY.EMPTY.SEARCH')
            : t('SOCIAL_MEDIA.LIBRARY.EMPTY.TITLE')
        }}
      </p>
    </div>
  </Dialog>
</template>
