<script setup>
// A short link ready to go out: the address to copy and its QR code.
import { computed, ref, shallowRef } from 'vue';
import { useI18n } from 'vue-i18n';
import QRCode from 'qrcode';
import { EXACT_TEXT, plainAddress } from 'dashboard/helper/shortLinks';

import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';

const emit = defineEmits(['copy']);

// Sharp enough to print on a flyer or a poster.
const QR_OPTIONS = { width: 1024, margin: 2, errorCorrectionLevel: 'M' };

const { t } = useI18n();

const dialogRef = ref(null);
// Kept as it came: the answer of the QR code is matched against it.
const link = shallowRef(null);
const isCreated = ref(false);
const qrCode = ref('');
const hasQrFailed = ref(false);

const address = computed(() => plainAddress(link.value?.short_url));
const name = computed(() => link.value?.title || '');

const open = async (shared, { created = false } = {}) => {
  link.value = shared;
  isCreated.value = created;
  qrCode.value = '';
  hasQrFailed.value = false;
  dialogRef.value?.open();
  try {
    const image = await QRCode.toDataURL(shared.short_url, QR_OPTIONS);
    // Another link may have been opened in the meantime.
    if (link.value === shared) qrCode.value = image;
  } catch {
    if (link.value === shared) hasQrFailed.value = true;
  }
};

const download = () => {
  const anchor = document.createElement('a');
  anchor.href = qrCode.value;
  anchor.download = `qr-code-${link.value.slug}.png`;
  anchor.click();
};

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialogRef"
    :title="
      isCreated
        ? t('SHORT_LINKS.SHARE.CREATED_TITLE')
        : t('SHORT_LINKS.SHARE.TITLE')
    "
    :cancel-button-label="t('SHORT_LINKS.SHARE.CLOSE')"
    :show-confirm-button="false"
    width="md"
    overflow-y-auto
  >
    <div
      v-if="link"
      class="flex flex-col min-w-0 gap-4"
      :class="EXACT_TEXT"
      data-testid="short-link-share"
    >
      <div class="flex flex-col min-w-0 gap-1">
        <span v-if="name" class="text-sm break-words text-n-slate-11">
          {{ name }}
        </span>
        <span
          class="text-base font-medium text-n-slate-12 [overflow-wrap:anywhere]"
          data-testid="short-link-share-url"
        >
          {{ address }}
        </span>
        <span class="text-xs text-n-slate-11 [overflow-wrap:anywhere]">
          {{ t('SHORT_LINKS.SHARE.OPENS') }} {{ link.target_url }}
        </span>
      </div>
      <Button
        type="button"
        icon="i-lucide-copy"
        class="w-full"
        :label="t('SHORT_LINKS.SHARE.COPY')"
        data-testid="short-link-share-copy"
        @click="emit('copy', link)"
      />
      <div class="flex flex-col items-center min-w-0 gap-3">
        <!-- White behind the code in both themes: a reader needs the contrast. -->
        <div
          class="flex items-center justify-center p-2 bg-white rounded-xl size-52 outline outline-1 -outline-offset-1 outline-n-container"
        >
          <img
            v-if="qrCode"
            :src="qrCode"
            :alt="t('SHORT_LINKS.SHARE.QR_ALT', { url: address })"
            class="size-full"
            data-testid="short-link-qr"
          />
          <p
            v-else-if="hasQrFailed"
            role="alert"
            class="mb-0 text-sm text-center text-[#b42318]"
          >
            {{ t('SHORT_LINKS.SHARE.QR_ERROR') }}
          </p>
          <Spinner v-else class="text-[#60646c]" />
        </div>
        <Button
          type="button"
          variant="faded"
          color="slate"
          size="sm"
          icon="i-lucide-download"
          :label="t('SHORT_LINKS.SHARE.DOWNLOAD')"
          :disabled="!qrCode"
          data-testid="short-link-qr-download"
          @click="download"
        />
        <p class="mb-0 text-xs text-center break-words text-n-slate-11">
          {{ t('SHORT_LINKS.SHARE.NOTE') }}
        </p>
      </div>
    </div>
  </Dialog>
</template>
