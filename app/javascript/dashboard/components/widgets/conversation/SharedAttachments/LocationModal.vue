<script setup>
import { computed, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useDebounceFn } from '@vueuse/core';
import SharedAttachmentsAPI from 'dashboard/api/sharedAttachments';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import ShareCard from './ShareCard.vue';
import ShareDialog from './ShareDialog.vue';
import { useShareModal } from './useShareModal';
import {
  ADDRESS_MAX,
  APPROXIMATE_FROM_METERS,
  NAME_MAX,
  formatCoordinates,
  mapUrl,
  parseMapInput,
} from './helpers';

// Sends a location: the one of the device, or a Google Maps link or coordinates
// pasted by the agent. No address goes to a search service.
const props = defineProps({
  conversationId: {
    type: Number,
    required: true,
  },
});

const { t } = useI18n();
const {
  dialogRef,
  isLoading,
  isSending,
  status,
  blockedMessage,
  canSend,
  open: openDialog,
  close,
  send: sendRequest,
} = useShareModal(props, 'location');

const form = reactive({ place: '', name: '', address: '' });
const position = ref(null);
const errorCode = ref('');
const isLocating = ref(false);
const isOpeningLink = ref(false);
// Only the last request counts: a slow answer never replaces a newer choice.
let lastRequest = 0;
let nameFromLink = '';

const startRequest = () => {
  lastRequest += 1;
  position.value = null;
  errorCode.value = '';
  isLocating.value = false;
  isOpeningLink.value = false;
  return lastRequest;
};

const reset = () => {
  startRequest();
  Object.assign(form, { place: '', name: '', address: '' });
  nameFromLink = '';
};

const open = () => {
  reset();
  return openDialog();
};

const useName = name => {
  // Never over a name typed by the agent.
  if (form.name && form.name !== nameFromLink) return;
  nameFromLink = name || '';
  form.name = nameFromLink;
};

const useResult = result => {
  if (!result) return;
  if (result.error) {
    errorCode.value = result.error;
    return;
  }
  position.value = { latitude: result.latitude, longitude: result.longitude };
  useName(result.name);
};

const openShortLink = useDebounceFn(async (link, request) => {
  if (request !== lastRequest) return;
  try {
    const { data } = await SharedAttachmentsAPI.resolveMapLink(
      props.conversationId,
      link
    );
    if (request !== lastRequest) return;
    const result = parseMapInput(data.url);
    useResult(result?.shortLink ? { error: 'LINK_NOT_OPENED' } : result);
  } catch {
    if (request === lastRequest) errorCode.value = 'LINK_NOT_OPENED';
  } finally {
    if (request === lastRequest) isOpeningLink.value = false;
  }
}, 400);

const onPlaceChange = value => {
  form.place = value;
  const request = startRequest();
  const result = parseMapInput(value);
  if (!result?.shortLink) {
    useResult(result);
    return;
  }
  isOpeningLink.value = true;
  openShortLink(result.shortLink, request);
};

const useCurrentLocation = () => {
  form.place = '';
  const request = startRequest();
  useName('');
  if (!navigator.geolocation) {
    errorCode.value = 'UNAVAILABLE';
    return;
  }
  isLocating.value = true;
  navigator.geolocation.getCurrentPosition(
    ({ coords }) => {
      if (request !== lastRequest) return;
      isLocating.value = false;
      position.value = {
        latitude: coords.latitude,
        longitude: coords.longitude,
        accuracy: coords.accuracy,
      };
    },
    error => {
      if (request !== lastRequest) return;
      isLocating.value = false;
      errorCode.value =
        error?.code === error?.PERMISSION_DENIED ? 'DENIED' : 'UNAVAILABLE';
    },
    { enableHighAccuracy: true, timeout: 15000, maximumAge: 0 }
  );
};

const errorMessage = computed(() =>
  errorCode.value ? t(`SHARE_IN_CHAT.LOCATION_ERRORS.${errorCode.value}`) : ''
);
const name = computed(() => form.name.trim());
const address = computed(() => form.address.trim());
const previewLines = computed(() =>
  [address.value, formatCoordinates(position.value)].filter(Boolean)
);
const approximateMessage = computed(() => {
  const accuracy = position.value?.accuracy;
  if (!accuracy || accuracy < APPROXIMATE_FROM_METERS) return '';
  const distance =
    accuracy < 1000
      ? t('SHARE_IN_CHAT.LOCATION_MODAL.METERS', {
          count: Math.round(accuracy),
        })
      : t('SHARE_IN_CHAT.LOCATION_MODAL.KILOMETERS', {
          count: Math.round(accuracy / 1000),
        });
  return t('SHARE_IN_CHAT.LOCATION_MODAL.APPROXIMATE', { distance });
});

const send = () => {
  if (!canSend.value || isLocating.value || isOpeningLink.value) return;
  if (!position.value) {
    errorCode.value ||= 'REQUIRED';
    return;
  }
  sendRequest(
    () =>
      SharedAttachmentsAPI.sendLocation(props.conversationId, {
        latitude: position.value.latitude,
        longitude: position.value.longitude,
        name: name.value,
        address: address.value,
      }),
    t('SHARE_IN_CHAT.LOCATION_MODAL.SUCCESS')
  );
};

const labelClass = 'text-heading-3 text-n-slate-12';
const optionalClass = 'text-xs font-normal text-n-slate-11';

defineExpose({ open, close });
</script>

<template>
  <ShareDialog
    ref="dialogRef"
    :title="t('SHARE_IN_CHAT.LOCATION_MODAL.TITLE')"
    :is-loading="isLoading"
    :is-sending="isSending"
    :can-reply="status.can_reply"
    :can-send="canSend && !isLocating && !isOpeningLink"
    :blocked-message="blockedMessage"
    @confirm="send"
    @close="reset"
  >
    <Button
      type="button"
      icon="i-lucide-locate-fixed"
      :label="t('SHARE_IN_CHAT.LOCATION_MODAL.USE_CURRENT')"
      :is-loading="isLocating"
      :disabled="isLocating"
      faded
      class="w-full"
      data-test-id="location-current"
      @click="useCurrentLocation"
    />

    <div class="flex flex-col gap-1">
      <label :class="labelClass" for="share-location-place">
        {{ t('SHARE_IN_CHAT.LOCATION_MODAL.PLACE') }}
      </label>
      <Input
        id="share-location-place"
        :model-value="form.place"
        autocomplete="off"
        :placeholder="t('SHARE_IN_CHAT.LOCATION_MODAL.PLACE_PLACEHOLDER')"
        data-test-id="location-place"
        @update:model-value="onPlaceChange"
      />
      <p
        v-if="errorMessage"
        class="mb-0 break-words text-label-small text-n-ruby-9"
        role="alert"
        data-test-id="location-error"
      >
        {{ errorMessage }}
      </p>
    </div>

    <div class="flex flex-col gap-1">
      <label :class="labelClass" for="share-location-name">
        {{ t('SHARE_IN_CHAT.LOCATION_MODAL.NAME') }}
        <span :class="optionalClass">({{ t('SHARE_IN_CHAT.OPTIONAL') }})</span>
      </label>
      <Input
        id="share-location-name"
        v-model="form.name"
        :maxlength="NAME_MAX"
        :placeholder="t('SHARE_IN_CHAT.LOCATION_MODAL.NAME_PLACEHOLDER')"
        data-test-id="location-name"
      />
    </div>

    <div class="flex flex-col gap-1">
      <label :class="labelClass" for="share-location-address">
        {{ t('SHARE_IN_CHAT.LOCATION_MODAL.ADDRESS') }}
        <span :class="optionalClass">({{ t('SHARE_IN_CHAT.OPTIONAL') }})</span>
      </label>
      <Input
        id="share-location-address"
        v-model="form.address"
        :maxlength="ADDRESS_MAX"
        :placeholder="t('SHARE_IN_CHAT.LOCATION_MODAL.ADDRESS_PLACEHOLDER')"
        data-test-id="location-address"
      />
    </div>

    <div v-if="position" class="flex flex-col gap-2" aria-live="polite">
      <span :class="labelClass">
        {{ t('SHARE_IN_CHAT.LOCATION_MODAL.PREVIEW') }}
      </span>
      <ShareCard
        icon="i-lucide-map-pin"
        :title="name || t('SHARE_IN_CHAT.LOCATION_MODAL.NO_NAME')"
        :lines="previewLines"
      >
        <a
          :href="mapUrl(position)"
          target="_blank"
          rel="noopener noreferrer nofollow"
          class="mt-1 text-sm font-medium text-n-blue-11 hover:underline w-fit"
          data-test-id="location-map"
        >
          {{ t('SHARE_IN_CHAT.LOCATION_MODAL.SEE_ON_MAP') }}
        </a>
      </ShareCard>
      <p
        v-if="approximateMessage"
        class="p-3 mb-0 text-sm rounded-lg bg-n-amber-3 text-n-amber-11"
        data-test-id="location-approximate"
      >
        {{ approximateMessage }}
      </p>
    </div>
  </ShareDialog>
</template>
