<script setup>
// "Biblioteca": the photos and videos kept to publish.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { formatBytes } from 'shared/helpers/FileHelper';

import Button from 'dashboard/components-next/button/Button.vue';
import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import PaginationFooter from 'dashboard/components-next/pagination/PaginationFooter.vue';
import ScreenTabs from 'dashboard/components-next/screenTabs/ScreenTabs.vue';
import CrmEmptyState from '../crm/components/CrmEmptyState.vue';
import CrmPageLayout from '../crm/components/CrmPageLayout.vue';
import CollectionBar from './components/CollectionBar.vue';
import FileDetails from './components/FileDetails.vue';
import FileGrid from './components/FileGrid.vue';
import FileSearch from './components/FileSearch.vue';
import UploadList from './components/UploadList.vue';
import { ACCEPTED_TYPES } from './media';
import { SOCIAL_ROUTES } from './social.routes';
import { useSocialFiles } from './useSocialFiles';
import { useSocialUploads } from './useSocialUploads';

const { t } = useI18n();
const route = useRoute();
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
} = useSocialFiles();

const details = ref(null);
const picker = ref(null);

const { uploads, isUploading, add, dismiss } = useSocialUploads({
  limits: computed(() => meta.value?.limits),
  onDone: () => load(),
});
const choose = event => {
  add(
    [...event.target.files],
    collectionId.value ? [Number(collectionId.value)] : []
  );
  event.target.value = '';
};

watch(
  () => [route.name, route.params.accountId],
  ([name, accountId], [, before] = []) => {
    if (name !== SOCIAL_ROUTES.LIBRARY) return;
    if (accountId !== before) collectionId.value = '';
    load();
  },
  { immediate: true }
);
</script>

<template>
  <CrmPageLayout
    :title="t('SOCIAL_MEDIA.LIBRARY.TITLE')"
    :description="t('SOCIAL_MEDIA.LIBRARY.DESCRIPTION')"
    stable-scrollbar
  >
    <template #tabs>
      <ScreenTabs group="posts" />
    </template>
    <template v-if="meta" #actions>
      <Button
        type="button"
        size="sm"
        icon="i-lucide-upload"
        :label="t('SOCIAL_MEDIA.LIBRARY.UPLOAD')"
        :is-loading="isUploading"
        data-testid="upload"
        @click="picker.click()"
      />
    </template>
    <input
      ref="picker"
      type="file"
      multiple
      class="hidden"
      :accept="ACCEPTED_TYPES"
      :aria-label="t('SOCIAL_MEDIA.LIBRARY.UPLOAD')"
      data-testid="file-picker"
      @change="choose"
    />

    <ListingState
      v-if="!meta || loadError"
      :is-loading="isPending"
      :error="loadError"
      @retry="load"
    />
    <template v-else>
      <p class="mb-0 text-xs text-n-slate-11">
        {{
          t('SOCIAL_MEDIA.LIBRARY.ACCEPTED', {
            image: formatBytes(meta.limits.image, 0),
            video: formatBytes(meta.limits.video, 0),
          })
        }}
      </p>
      <UploadList v-if="uploads.length" :uploads="uploads" @dismiss="dismiss" />
      <CollectionBar
        v-model="collectionId"
        :collections="collections"
        @changed="load"
      />
      <FileSearch v-model:search="search" v-model:kind="kind" />

      <div
        v-if="files.length"
        class="relative flex flex-col gap-4"
        :class="{ 'opacity-60': isPending }"
        :aria-busy="isPending"
      >
        <FileGrid :files="files" @open="details.open($event)" />
        <PaginationFooter
          v-if="meta.total > meta.per_page"
          v-model:current-page="page"
          class="!px-0"
          :total-items="meta.total"
          :items-per-page="meta.per_page"
          current-page-info="SOCIAL_MEDIA.LIBRARY.PAGE_INFO"
        />
      </div>
      <CrmEmptyState
        v-else-if="!isFiltered && !collectionId"
        icon="i-lucide-images"
        :title="t('SOCIAL_MEDIA.LIBRARY.EMPTY.TITLE')"
        :hint="t('SOCIAL_MEDIA.LIBRARY.EMPTY.HINT')"
      />
      <p v-else class="py-10 mb-0 text-sm text-center text-n-slate-11">
        {{
          isFiltered
            ? t('SOCIAL_MEDIA.LIBRARY.EMPTY.SEARCH')
            : t('SOCIAL_MEDIA.LIBRARY.EMPTY.COLLECTION')
        }}
      </p>
    </template>
    <FileDetails ref="details" :collections="collections" @changed="load" />
  </CrmPageLayout>
</template>
