<script setup>
// The photos and videos of a post, in order: from the library or from the
// device. What comes from the device is kept in the library too.
import { onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import SocialFilesAPI from 'dashboard/api/socialFiles';

import Button from 'dashboard/components-next/button/Button.vue';
import LibraryDialog from './LibraryDialog.vue';
import MediaPreview from './MediaPreview.vue';
import UploadList from './UploadList.vue';
import { ACCEPTED_TYPES, PHOTO_TYPES } from '../media';
import { useSocialUploads } from '../useSocialUploads';

const props = defineProps({
  max: { type: Number, default: 10 },
  photosOnly: { type: Boolean, default: false },
});
const files = defineModel({ type: Array, required: true });
const isUploadingModel = defineModel('uploading', { type: Boolean });

const { t } = useI18n();
const library = ref(null);
const picker = ref(null);
const limits = ref(null);

const { uploads, isUploading, add, dismiss } = useSocialUploads({
  limits,
  onDone: sent => {
    const all =
      props.max === 1 && sent.length ? sent : [...files.value, ...sent];
    if (all.length > props.max)
      useAlert(
        t('SOCIAL_MEDIA.COMPOSE.MEDIA.TOO_MANY', { max: props.max }, props.max)
      );
    files.value = all.slice(0, props.max);
  },
});
watch(isUploading, value => {
  isUploadingModel.value = value;
});

const choose = event => {
  add([...event.target.files]);
  event.target.value = '';
};
const remove = index => {
  files.value = files.value.filter((_, position) => position !== index);
};
const move = (index, step) => {
  const list = [...files.value];
  list.splice(index + step, 0, ...list.splice(index, 1));
  files.value = list;
};

// Without the limits, the server still tells which file is too big.
onMounted(async () => {
  const response = await SocialFilesAPI.get().catch(() => null);
  limits.value = response?.data.meta.limits;
});
</script>

<template>
  <fieldset class="flex flex-col min-w-0 gap-3 p-0 m-0 border-0">
    <legend class="p-0 mb-2 text-sm font-medium text-n-slate-12">
      {{
        photosOnly
          ? t('SOCIAL_MEDIA.COMPOSE.MEDIA.PHOTO')
          : t('SOCIAL_MEDIA.COMPOSE.MEDIA.LABEL', max)
      }}
    </legend>
    <ul v-if="files.length" class="flex flex-wrap gap-3 p-0 m-0 list-none">
      <li
        v-for="(file, index) in files"
        :key="file.id"
        class="flex flex-col items-center gap-1"
        data-testid="chosen-file"
      >
        <MediaPreview :file="file" class="rounded-lg size-28" />
        <div class="flex">
          <template v-if="files.length > 1">
            <Button
              type="button"
              size="xs"
              variant="ghost"
              color="slate"
              icon="i-lucide-chevron-left"
              class="rtl:rotate-180"
              :disabled="!index"
              :aria-label="
                t('SOCIAL_MEDIA.COMPOSE.MEDIA.EARLIER', { name: file.name })
              "
              data-testid="move-earlier"
              @click="move(index, -1)"
            />
            <Button
              type="button"
              size="xs"
              variant="ghost"
              color="slate"
              icon="i-lucide-chevron-right"
              class="rtl:rotate-180"
              :disabled="index === files.length - 1"
              :aria-label="
                t('SOCIAL_MEDIA.COMPOSE.MEDIA.LATER', { name: file.name })
              "
              data-testid="move-later"
              @click="move(index, 1)"
            />
          </template>
          <Button
            type="button"
            size="xs"
            variant="ghost"
            color="ruby"
            icon="i-lucide-x"
            :aria-label="
              t('SOCIAL_MEDIA.COMPOSE.MEDIA.REMOVE', { name: file.name })
            "
            data-testid="remove-file"
            @click="remove(index)"
          />
        </div>
      </li>
    </ul>
    <UploadList v-if="uploads.length" :uploads="uploads" @dismiss="dismiss" />
    <div class="flex flex-wrap gap-2">
      <Button
        type="button"
        size="sm"
        variant="faded"
        color="slate"
        icon="i-lucide-images"
        :label="t('SOCIAL_MEDIA.COMPOSE.MEDIA.FROM_LIBRARY')"
        data-testid="from-library"
        @click="library.open(files)"
      />
      <Button
        type="button"
        size="sm"
        variant="faded"
        color="slate"
        icon="i-lucide-upload"
        :label="t('SOCIAL_MEDIA.COMPOSE.MEDIA.FROM_DEVICE')"
        :disabled="max > 1 && files.length >= max"
        :is-loading="isUploading"
        @click="picker.click()"
      />
    </div>
    <input
      ref="picker"
      type="file"
      :multiple="max > 1"
      class="hidden"
      :accept="photosOnly ? PHOTO_TYPES : ACCEPTED_TYPES"
      :aria-label="t('SOCIAL_MEDIA.COMPOSE.MEDIA.FROM_DEVICE')"
      data-testid="file-picker"
      @change="choose"
    />
    <p class="mb-0 text-xs text-n-slate-11">
      {{
        photosOnly
          ? t('SOCIAL_MEDIA.COMPOSE.MEDIA.PHOTO_HINT')
          : t('SOCIAL_MEDIA.COMPOSE.MEDIA.HINT', { max }, max)
      }}
    </p>
    <LibraryDialog
      ref="library"
      :max="max"
      :photos-only="photosOnly"
      @choose="files = $event"
    />
  </fieldset>
</template>
