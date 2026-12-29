<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import {
  formatCents,
  formatIsoDate,
  isHttpsLink,
} from 'dashboard/components/widgets/conversation/PaymentRequests/helpers';
import { splitPaymentMessage } from 'dashboard/helper/paymentRequestSettings';

// What a "Solicitar pagamento" message shows, in the conversation and in the
// preview of the settings page. A message carries the texts the account had when
// it was sent; without them, the default ones.
const props = defineProps({
  request: { type: Object, required: true },
});

const { t } = useI18n();

const amount = computed(() => formatCents(props.request.amountCents));
const dueDate = computed(() => formatIsoDate(props.request.dueDate));
const messageParts = computed(() =>
  props.request.messageTemplate
    ? splitPaymentMessage(props.request.messageTemplate)
    : null
);
const labelOf = (method, fallback) =>
  props.request.labels?.[method] || t(fallback);
const viaLabel = computed(() =>
  props.request.via === 'interactive'
    ? t('PAYMENT_REQUEST.CARD.VIA_CLOUD')
    : t('PAYMENT_REQUEST.CARD.VIA_TEXT')
);
// Only https links become clickable (no javascript: or other schemes).
const paymentLink = computed(() =>
  isHttpsLink(props.request.paymentLink) ? props.request.paymentLink : null
);
const requestedBy = computed(() => props.request.requestedBy?.name);

const copy = async (value, message) => {
  try {
    await copyTextToClipboard(value);
    useAlert(message);
  } catch {
    // Clipboard blocked by the browser: nothing else to do here.
  }
};

const buttonClass =
  'flex items-center justify-center w-full min-w-0 gap-2 px-3 py-2 text-sm font-medium rounded-lg bg-n-solid-1 text-n-slate-12 outline outline-1 outline-offset-[-1px] outline-n-weak hover:bg-n-alpha-2 transition-colors';
</script>

<template>
  <div class="flex flex-col gap-3 min-w-0">
    <span
      class="self-start inline-flex items-center gap-1 px-2 py-0.5 rounded-full text-xxs font-semibold uppercase tracking-wide bg-n-alpha-2 text-n-slate-11"
    >
      <span class="i-lucide-receipt size-3 shrink-0" />
      {{ t('PAYMENT_REQUEST.CARD.LABEL') }}
    </span>
    <p class="mb-0 text-2xl font-semibold break-words" data-payment-amount>
      {{ amount }}
    </p>
    <p
      v-if="messageParts"
      class="mb-0 text-sm break-words whitespace-pre-line"
      data-payment-message
    >
      <template v-for="(part, index) in messageParts" :key="index">
        <strong v-if="index">{{ request.description }}</strong>
        <span>{{ part }}</span>
      </template>
    </p>
    <p v-else class="mb-0 text-sm break-words">
      {{ t('PAYMENT_REQUEST.CARD.SENTENCE_BEFORE') }}
      <strong
        class="after:content-['.'] after:font-normal"
        data-payment-description
      >
        {{ request.description }}
      </strong>
      {{ t('PAYMENT_REQUEST.CARD.SENTENCE_AFTER') }}
    </p>
    <p
      v-if="dueDate"
      class="flex items-center gap-1 mb-0 text-sm text-n-slate-11"
      data-payment-due-date
    >
      <span class="i-lucide-calendar size-4 shrink-0" />
      {{ t('PAYMENT_REQUEST.CARD.DUE_DATE', { date: dueDate }) }}
    </p>
    <div class="flex flex-col gap-2">
      <button
        v-if="request.pixCode"
        type="button"
        :class="buttonClass"
        :title="t('PAYMENT_REQUEST.CARD.COPY_PIX_TITLE')"
        data-payment-copy-pix
        @click="copy(request.pixCode, t('PAYMENT_REQUEST.CARD.COPIED_PIX'))"
      >
        <span class="i-lucide-qr-code size-4 shrink-0" />
        <span class="min-w-0 text-center break-words">{{
          labelOf('pix', 'PAYMENT_REQUEST.CARD.COPY_PIX')
        }}</span>
      </button>
      <button
        v-if="request.boletoLine"
        type="button"
        :class="buttonClass"
        :title="t('PAYMENT_REQUEST.CARD.COPY_BOLETO_TITLE')"
        data-payment-copy-boleto
        @click="
          copy(request.boletoLine, t('PAYMENT_REQUEST.CARD.COPIED_BOLETO'))
        "
      >
        <span class="i-lucide-barcode size-4 shrink-0" />
        <span class="min-w-0 text-center break-words">
          {{ labelOf('boleto', 'PAYMENT_REQUEST.CARD.COPY_BOLETO') }}
        </span>
      </button>
      <a
        v-if="paymentLink"
        :href="paymentLink"
        target="_blank"
        rel="noopener noreferrer"
        :class="buttonClass"
        :title="t('PAYMENT_REQUEST.CARD.OPEN_LINK_TITLE')"
        data-payment-open-link
      >
        <span class="i-lucide-external-link size-4 shrink-0" />
        <span class="min-w-0 text-center break-words">{{
          labelOf('link', 'PAYMENT_REQUEST.CARD.OPEN_LINK')
        }}</span>
      </a>
    </div>
    <p class="mb-0 text-xs break-words text-n-slate-11">
      {{ viaLabel }}
      <template v-if="requestedBy">
        {{ t('PAYMENT_REQUEST.CARD.REQUESTED_BY', { name: requestedBy }) }}
      </template>
    </p>
  </div>
</template>
