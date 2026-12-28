<script setup>
// A file of the library: see it whole, rename it, choose its collections, see
// where it was used, download it or delete it.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useExactTimestamp } from 'shared/composables/useExactTimestamp';
import { formatBytes } from 'shared/helpers/FileHelper';
import SocialFilesAPI from 'dashboard/api/socialFiles';

import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import AdPicture from '../../crm/ads/AdPicture.vue';
import { errorText } from '../../instagramComments/errors';
import { formatDuration } from '../media';
import NetworkName from './NetworkName.vue';
import StatusLabel from './StatusLabel.vue';
import { isStory } from '../stories/story';

defineProps({
  collections: { type: Array, required: true },
});
const emit = defineEmits(['changed']);

const { t } = useI18n();
const exactTimestamp = useExactTimestamp();

const dialog = ref(null);
const deleteDialog = ref(null);
const file = ref(null);
const name = ref('');
const collectionIds = ref([]);
const isBusy = ref(false);
const uses = ref(null); // null until they are known

const facts = computed(() => {
  const {
    byte_size: size,
    width,
    height,
    duration_ms: duration,
    created_at: createdAt,
    created_by: author,
  } = file.value;
  const date = exactTimestamp(createdAt);
  return [
    [t('SOCIAL_MEDIA.LIBRARY.FILE.SIZE'), formatBytes(size, 1)],
    width &&
      height && [
        t('SOCIAL_MEDIA.LIBRARY.FILE.MEASURES'),
        t('SOCIAL_MEDIA.LIBRARY.FILE.MEASURES_VALUE', { width, height }),
      ],
    duration && [
      t('SOCIAL_MEDIA.LIBRARY.FILE.DURATION'),
      formatDuration(duration),
    ],
    [
      t('SOCIAL_MEDIA.LIBRARY.FILE.ADDED'),
      author
        ? t('SOCIAL_MEDIA.LIBRARY.FILE.ADDED_BY', { date, name: author })
        : date,
    ],
  ].filter(Boolean);
});

const open = async chosen => {
  file.value = chosen;
  name.value = chosen.name;
  collectionIds.value = [...chosen.collection_ids];
  dialog.value.open();
  uses.value = null;
  try {
    const { data } = await SocialFilesAPI.uses(chosen.id);
    if (file.value === chosen) uses.value = data.payload;
  } catch {
    // The rest of the file is still good.
  }
};
const timeOf = ({ scheduled_at: scheduledAt, published_at: publishedAt }) => {
  const time = publishedAt || scheduledAt;
  return time ? exactTimestamp(time) : '';
};

const toggle = id => {
  collectionIds.value = collectionIds.value.includes(id)
    ? collectionIds.value.filter(chosen => chosen !== id)
    : [...collectionIds.value, id];
};

const run = async (request, { done, failed }) => {
  if (isBusy.value) return;
  isBusy.value = true;
  try {
    await request();
    deleteDialog.value.close();
    dialog.value.close();
    useAlert(done);
    emit('changed');
  } catch (error) {
    useAlert(errorText(error, failed));
  } finally {
    isBusy.value = false;
  }
};
const save = () =>
  name.value.trim() &&
  run(
    () =>
      SocialFilesAPI.update(file.value.id, {
        name: name.value.trim(),
        collection_ids: collectionIds.value,
      }),
    {
      done: t('SOCIAL_MEDIA.LIBRARY.FILE.SAVED'),
      failed: t('SOCIAL_MEDIA.LIBRARY.FILE.SAVE_ERROR'),
    }
  );
const destroy = () =>
  run(() => SocialFilesAPI.delete(file.value.id), {
    done: t('SOCIAL_MEDIA.LIBRARY.FILE.DELETED'),
    failed: t('SOCIAL_MEDIA.LIBRARY.FILE.DELETE_ERROR'),
  });

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialog"
    width="lg"
    overflow-y-auto
    :title="t('SOCIAL_MEDIA.LIBRARY.FILE.TITLE')"
    :confirm-button-label="t('SOCIAL_MEDIA.LIBRARY.FILE.SAVE')"
    :is-loading="isBusy"
    :disable-confirm-button="!name.trim()"
    @confirm="save"
  >
    <div v-if="file" class="flex flex-col gap-4" data-testid="file-details">
      <video
        v-if="file.kind === 'video'"
        :src="file.url"
        controls
        playsinline
        preload="metadata"
        class="w-full rounded-xl max-h-72 bg-n-alpha-2"
      />
      <AdPicture
        v-else
        :src="file.url"
        class="w-full !object-contain rounded-xl max-h-72 min-h-24"
      />

      <Input
        v-model="name"
        :label="t('SOCIAL_MEDIA.LIBRARY.FILE.NAME')"
        maxlength="255"
      />

      <fieldset class="flex flex-col gap-2 p-0 m-0 border-0">
        <legend class="mb-1 text-heading-3 text-n-slate-12">
          {{ t('SOCIAL_MEDIA.LIBRARY.COLLECTIONS.LABEL') }}
        </legend>
        <p v-if="!collections.length" class="mb-0 text-sm text-n-slate-11">
          {{ t('SOCIAL_MEDIA.LIBRARY.COLLECTIONS.NONE') }}
        </p>
        <label
          v-for="collection in collections"
          :key="collection.id"
          class="flex items-center gap-2 text-sm text-n-slate-12"
        >
          <Checkbox
            class="shrink-0"
            :model-value="collectionIds.includes(collection.id)"
            @change="toggle(collection.id)"
          />
          <span class="min-w-0 [overflow-wrap:anywhere]">
            {{ collection.name }}
          </span>
        </label>
      </fieldset>

      <dl class="flex flex-col gap-1 m-0 text-sm">
        <div
          v-for="[label, value] in facts"
          :key="label"
          class="flex flex-wrap gap-x-2"
        >
          <dt class="font-normal text-n-slate-11">{{ label }}</dt>
          <dd class="m-0 text-n-slate-12">{{ value }}</dd>
        </div>
      </dl>

      <section
        v-if="uses"
        class="flex flex-col gap-2 text-sm"
        data-testid="file-uses"
      >
        <h4 class="mb-0 text-heading-3 text-n-slate-12">
          {{ t('SOCIAL_MEDIA.LIBRARY.FILE.USES') }}
        </h4>
        <p v-if="!uses.length" class="mb-0 text-n-slate-11">
          {{ t('SOCIAL_MEDIA.LIBRARY.FILE.NO_USES') }}
        </p>
        <ul v-else class="flex flex-col gap-3 p-0 m-0 list-none">
          <li v-for="use in uses" :key="use.id" class="flex flex-col gap-1">
            <span class="break-words text-n-slate-12 line-clamp-2">
              {{
                isStory(use)
                  ? t('SOCIAL_STORIES.STORY')
                  : use.caption || t('SOCIAL_MEDIA.POSTS.NO_CAPTION')
              }}
            </span>
            <span
              class="flex flex-wrap items-center text-xs gap-x-3 gap-y-1 text-n-slate-11"
            >
              <StatusLabel :status="use.status" :kind="use.kind" />
              <NetworkName
                v-for="network in use.networks"
                :key="network"
                :network="network"
              />
              <span v-if="timeOf(use)">{{ timeOf(use) }}</span>
            </span>
          </li>
        </ul>
      </section>

      <div class="flex flex-wrap gap-2">
        <a
          :href="file.download_url"
          class="inline-flex items-center h-8 gap-2 px-3 text-sm font-medium rounded-lg bg-n-alpha-2 text-n-slate-12 hover:bg-n-alpha-3"
        >
          <span class="i-lucide-download size-4 shrink-0" />
          {{ t('SOCIAL_MEDIA.LIBRARY.FILE.DOWNLOAD') }}
        </a>
        <Button
          type="button"
          size="sm"
          color="ruby"
          variant="faded"
          icon="i-lucide-trash-2"
          :label="t('SOCIAL_MEDIA.LIBRARY.FILE.DELETE')"
          data-testid="delete-file"
          @click="deleteDialog.open()"
        />
      </div>
    </div>
  </Dialog>

  <Dialog
    ref="deleteDialog"
    type="alert"
    width="md"
    :title="t('SOCIAL_MEDIA.LIBRARY.FILE.DELETE_TITLE')"
    :confirm-button-label="t('SOCIAL_MEDIA.LIBRARY.FILE.DELETE')"
    :is-loading="isBusy"
    @confirm="destroy"
  >
    <template v-if="file" #description>
      <p class="mb-0 text-sm text-n-slate-11 [overflow-wrap:anywhere]">
        {{ t('SOCIAL_MEDIA.LIBRARY.FILE.DELETE_HINT', { name: file.name }) }}
      </p>
    </template>
  </Dialog>
</template>
