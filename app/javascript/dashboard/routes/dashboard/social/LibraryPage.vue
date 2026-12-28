<script setup>
// "Biblioteca": the photos and videos kept to publish.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useDebounceFn } from '@vueuse/core';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import { formatBytes } from 'shared/helpers/FileHelper';
import SocialCollectionsAPI from 'dashboard/api/socialCollections';
import SocialFilesAPI from 'dashboard/api/socialFiles';

import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import PaginationFooter from 'dashboard/components-next/pagination/PaginationFooter.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import CrmEmptyState from '../crm/components/CrmEmptyState.vue';
import CrmPageLayout from '../crm/components/CrmPageLayout.vue';
import CollectionBar from './components/CollectionBar.vue';
import FileDetails from './components/FileDetails.vue';
import FileGrid from './components/FileGrid.vue';
import UploadList from './components/UploadList.vue';
import { ACCEPTED_TYPES } from './media';
import { SOCIAL_ROUTES } from './social.routes';
import { useSocialUploads } from './useSocialUploads';

const SEARCH_DELAY = 300;

const { t } = useI18n();
const route = useRoute();
const { run, isPending } = useAbortableRequest();

const files = ref([]);
const meta = ref(null); // { total, per_page, limits }
const collections = ref([]);
const loadError = ref('');

const search = ref('');
const searched = ref(''); // what the list shows, a moment after the typing
const kind = ref('');
const collectionId = ref('');
const page = ref(1);

const details = ref(null);
const picker = ref(null);

const isFiltered = computed(() => Boolean(searched.value || kind.value));
const kinds = computed(() => [
  { value: '', label: t('SOCIAL_MEDIA.LIBRARY.KIND.ALL') },
  { value: 'image', label: t('SOCIAL_MEDIA.LIBRARY.KIND.IMAGE') },
  { value: 'video', label: t('SOCIAL_MEDIA.LIBRARY.KIND.VIDEO') },
]);

const load = async () => {
  loadError.value = '';
  try {
    const responses = await run(signal =>
      Promise.all([
        SocialFilesAPI.get({
          q: searched.value || undefined,
          kind: kind.value || undefined,
          collection_id: collectionId.value || undefined,
          page: page.value,
          signal,
        }),
        SocialCollectionsAPI.get(),
      ])
    );
    if (!responses) return;
    const [{ data }, { data: collectionData }] = responses;
    files.value = data.payload;
    meta.value = data.meta;
    collections.value = collectionData.payload;
    // The last file of the last page may be gone.
    if (!files.value.length && page.value > 1) page.value = 1;
  } catch {
    loadError.value = t('SOCIAL_MEDIA.LIBRARY.LOAD_ERROR');
  }
};

const { uploads, isUploading, add, dismiss } = useSocialUploads({
  limits: computed(() => meta.value?.limits),
  onDone: load,
});
const choose = event => {
  add(
    [...event.target.files],
    collectionId.value ? [Number(collectionId.value)] : []
  );
  event.target.value = '';
};

watch(
  () => route.params.accountId,
  () => {
    collectionId.value = '';
  }
);
watch(
  search,
  useDebounceFn(text => {
    searched.value = text.trim();
  }, SEARCH_DELAY)
);
watch([searched, kind, collectionId], () => {
  page.value = 1;
});
watch(
  () => [
    route.name,
    route.params.accountId,
    searched.value,
    kind.value,
    collectionId.value,
    page.value,
  ],
  ([name]) => name === SOCIAL_ROUTES.LIBRARY && load(),
  { immediate: true }
);
</script>

<template>
  <CrmPageLayout
    :title="t('SOCIAL_MEDIA.LIBRARY.TITLE')"
    :description="t('SOCIAL_MEDIA.LIBRARY.DESCRIPTION')"
    stable-scrollbar
  >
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
      <div class="flex flex-wrap items-center gap-3">
        <Input
          v-model="search"
          type="search"
          size="sm"
          class="flex-1 min-w-48 sm:max-w-xs"
          :placeholder="t('SOCIAL_MEDIA.LIBRARY.SEARCH')"
          :aria-label="t('SOCIAL_MEDIA.LIBRARY.SEARCH')"
        />
        <Select
          v-model="kind"
          :options="kinds"
          :aria-label="t('SOCIAL_MEDIA.LIBRARY.KIND.LABEL')"
        />
      </div>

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
