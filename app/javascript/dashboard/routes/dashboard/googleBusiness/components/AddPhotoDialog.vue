<script setup>
// One photo of the library, or of the device, to a profile on Google.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import GoogleBusinessAPI from 'dashboard/api/googleBusiness';

import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import MediaPicker from '../../social/components/MediaPicker.vue';
import { errorText } from '../../instagramComments/errors';

const props = defineProps({
  profileId: { type: Number, required: true },
});
const emit = defineEmits(['added']);

const DEFAULT = 'additional';
// The profile has one of each.
const ONLY_ONE = ['cover', 'profile'];
const CATEGORIES = [
  DEFAULT,
  ...ONLY_ONE,
  'exterior',
  'interior',
  'product',
  'at_work',
  'teams',
  'food_and_drink',
  'menu',
  'common_area',
  'rooms',
];

const { t } = useI18n();
const dialog = ref(null);
const files = ref([]);
const category = ref(DEFAULT);
const isUploading = ref(false);
const isSending = ref(false);
const sendError = ref('');

/* eslint-disable @intlify/vue-i18n/no-dynamic-keys */
const categories = computed(() =>
  CATEGORIES.map(value => ({
    value,
    label: t(`GOOGLE_BUSINESS.PHOTOS.CATEGORIES.${value.toUpperCase()}`),
  }))
);
/* eslint-enable @intlify/vue-i18n/no-dynamic-keys */

const open = () => {
  files.value = [];
  category.value = DEFAULT;
  isUploading.value = false;
  sendError.value = '';
  dialog.value.open();
};
const send = async () => {
  isSending.value = true;
  sendError.value = '';
  try {
    await GoogleBusinessAPI.addPhoto(props.profileId, {
      fileId: files.value[0].id,
      category: category.value,
    });
    useAlert(t('GOOGLE_BUSINESS.PHOTOS.ADD.DONE'));
    dialog.value.close();
    emit('added');
  } catch (error) {
    sendError.value = errorText(error, t('GOOGLE_BUSINESS.REQUEST_ERROR'));
  }
  isSending.value = false;
};

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialog"
    width="md"
    overflow-y-auto
    :title="t('GOOGLE_BUSINESS.PHOTOS.ADD.TITLE')"
    :description="t('GOOGLE_BUSINESS.PHOTOS.ADD.HINT')"
    :confirm-button-label="t('GOOGLE_BUSINESS.PHOTOS.ADD.CONFIRM')"
    :disable-confirm-button="!files.length || isUploading"
    :disable-close="isSending"
    :is-loading="isSending"
    @confirm="send"
  >
    <MediaPicker
      v-model="files"
      v-model:uploading="isUploading"
      :max="1"
      photos-only
    />
    <div class="flex flex-col gap-2">
      <label
        for="google-photo-category"
        class="mb-0 text-sm font-medium text-n-slate-12"
      >
        {{ t('GOOGLE_BUSINESS.PHOTOS.ADD.CATEGORY') }}
      </label>
      <Select
        id="google-photo-category"
        v-model="category"
        :options="categories"
        class="max-w-full [&>select]:max-w-full"
      />
      <p
        v-if="ONLY_ONE.includes(category)"
        class="mb-0 text-xs text-n-slate-11"
      >
        {{ t('GOOGLE_BUSINESS.PHOTOS.ADD.ONLY_ONE') }}
      </p>
    </div>
    <p
      v-if="sendError"
      role="alert"
      class="p-3 mb-0 text-sm break-words rounded-xl bg-n-ruby-2 text-n-ruby-11"
    >
      {{ sendError }}
    </p>
  </Dialog>
</template>
