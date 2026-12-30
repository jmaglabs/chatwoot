<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import { useNumberFormatter } from 'shared/composables/useNumberFormatter';
import GoogleBusinessAPI from 'dashboard/api/googleBusiness';

import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import AdPicture from '../../crm/ads/AdPicture.vue';
import { formatReportDate } from '../../settings/reports/helpers/reportDates';
import { errorText } from '../../instagramComments/errors';
import AddPhotoDialog from './AddPhotoDialog.vue';

const props = defineProps({
  profileId: { type: Number, required: true },
});

const { t, locale } = useI18n();
const { formatFullNumber } = useNumberFormatter();
const { run, isPending } = useAbortableRequest();

const photos = ref(null);
const total = ref(0);
const nextPageToken = ref(null);
const loadError = ref('');
const addDialog = ref(null);
const removeDialog = ref(null);
const removing = ref(null);
const isRemoving = ref(false);

/* eslint-disable @intlify/vue-i18n/no-dynamic-keys */
const categoryOf = ({ category }) =>
  t(`GOOGLE_BUSINESS.PHOTOS.CATEGORIES.${(category || 'other').toUpperCase()}`);
/* eslint-enable @intlify/vue-i18n/no-dynamic-keys */
const factsOf = ({ created_at: createdAt, views }) =>
  [
    createdAt && formatReportDate(new Date(createdAt * 1000), locale.value),
    views &&
      t(
        'GOOGLE_BUSINESS.PHOTOS.VIEWS',
        { count: formatFullNumber(views) },
        views
      ),
  ]
    .filter(Boolean)
    .join(' · ');
const isFirstLoad = computed(() => isPending.value && !photos.value);

const read = async pageToken => {
  const response = await run(signal =>
    GoogleBusinessAPI.getPhotos(props.profileId, { pageToken, signal })
  );
  if (!response) return;
  const { payload, meta } = response.data;
  photos.value = pageToken ? [...photos.value, ...payload] : payload;
  total.value = meta.total;
  nextPageToken.value = meta.next_page_token;
};
const textOf = error =>
  errorText(error, t('GOOGLE_BUSINESS.PHOTOS.LOAD_ERROR'));
const load = async () => {
  photos.value = null;
  loadError.value = '';
  try {
    await read();
  } catch (error) {
    loadError.value = textOf(error);
  }
};
const loadMore = async () => {
  try {
    await read(nextPageToken.value);
  } catch (error) {
    useAlert(textOf(error));
  }
};
onMounted(load);

const askToRemove = photo => {
  removing.value = photo;
  removeDialog.value.open();
};
const remove = async () => {
  isRemoving.value = true;
  try {
    await GoogleBusinessAPI.deletePhoto(props.profileId, removing.value.id);
    // Google may still list it for a while.
    photos.value = photos.value.filter(photo => photo !== removing.value);
    total.value -= 1;
    useAlert(t('GOOGLE_BUSINESS.PHOTOS.REMOVE.DONE'));
  } catch (error) {
    useAlert(errorText(error, t('GOOGLE_BUSINESS.REQUEST_ERROR')));
  }
  isRemoving.value = false;
  removeDialog.value.close();
};
</script>

<template>
  <div class="flex flex-col min-w-0 gap-4">
    <ListingState
      v-if="!photos"
      :is-loading="isFirstLoad"
      :error="loadError"
      @retry="load"
    />
    <template v-else>
      <div class="flex flex-wrap items-center justify-between gap-3">
        <p class="mb-0 text-sm text-n-slate-11">
          {{
            t(
              'GOOGLE_BUSINESS.PHOTOS.COUNT',
              { count: formatFullNumber(total || photos.length) },
              total || photos.length
            )
          }}
        </p>
        <Button
          type="button"
          size="sm"
          icon="i-lucide-plus"
          :label="t('GOOGLE_BUSINESS.PHOTOS.ADD.ACTION')"
          data-testid="add-google-photo"
          @click="addDialog.open()"
        />
      </div>
      <ListingState
        v-if="!photos.length"
        :message="t('GOOGLE_BUSINESS.PHOTOS.EMPTY')"
      />
      <ul
        v-else
        class="grid grid-cols-2 gap-4 p-0 m-0 list-none sm:grid-cols-3 lg:grid-cols-4"
      >
        <li
          v-for="photo in photos"
          :key="photo.id"
          class="flex flex-col min-w-0 gap-1.5"
          data-testid="google-photo"
        >
          <component
            :is="photo.url ? 'a' : 'span'"
            :href="photo.url || undefined"
            :target="photo.url ? '_blank' : undefined"
            :rel="photo.url ? 'noopener noreferrer' : undefined"
            :aria-label="
              photo.url
                ? t('GOOGLE_BUSINESS.PHOTOS.OPEN', {
                    category: categoryOf(photo),
                  })
                : undefined
            "
            class="relative block overflow-hidden rounded-lg"
          >
            <AdPicture
              :src="photo.thumbnail_url || ''"
              class="w-full aspect-square"
            />
            <span
              v-if="photo.video"
              class="absolute flex p-1 text-white rounded-md bottom-1.5 end-1.5 bg-n-black/70"
            >
              <span class="i-lucide-play size-3.5" />
            </span>
          </component>
          <div class="flex items-start justify-between gap-1">
            <div class="flex flex-col min-w-0 gap-0.5 pt-1">
              <span class="text-sm break-words text-n-slate-12">
                {{ categoryOf(photo) }}
              </span>
              <span
                v-if="factsOf(photo)"
                class="text-xs break-words text-n-slate-11"
              >
                {{ factsOf(photo) }}
              </span>
            </div>
            <Button
              type="button"
              size="sm"
              variant="ghost"
              color="ruby"
              icon="i-lucide-trash-2"
              class="shrink-0"
              :aria-label="
                t('GOOGLE_BUSINESS.PHOTOS.REMOVE.LABEL', {
                  category: categoryOf(photo),
                })
              "
              data-testid="remove-google-photo"
              @click="askToRemove(photo)"
            />
          </div>
        </li>
      </ul>
      <Button
        v-if="nextPageToken"
        type="button"
        size="sm"
        variant="faded"
        color="slate"
        class="self-center shrink-0"
        :label="t('SOCIAL_MEDIA.POSTS.LOAD_MORE')"
        :is-loading="isPending"
        :disabled="isPending"
        data-testid="more-google-photos"
        @click="loadMore"
      />
    </template>

    <AddPhotoDialog ref="addDialog" :profile-id="profileId" @added="load" />
    <Dialog
      ref="removeDialog"
      type="alert"
      width="md"
      :title="t('GOOGLE_BUSINESS.PHOTOS.REMOVE.TITLE')"
      :description="t('GOOGLE_BUSINESS.PHOTOS.REMOVE.HINT')"
      :confirm-button-label="t('GOOGLE_BUSINESS.PHOTOS.REMOVE.CONFIRM')"
      :is-loading="isRemoving"
      @confirm="remove"
    />
  </div>
</template>
