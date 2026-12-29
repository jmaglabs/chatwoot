<script setup>
import { computed } from 'vue';
import BaseBubble from './Base.vue';
import PaymentRequestCard from '../PaymentRequestCard.vue';
import { useMessageContext } from '../provider.js';

// Card of a "Solicitar pagamento" message (content_attributes.payment_request).
const { contentAttributes } = useMessageContext();

const request = computed(() => contentAttributes.value?.paymentRequest ?? {});
</script>

<template>
  <BaseBubble
    class="px-4 py-3 w-full max-w-80 min-w-0"
    data-bubble-name="payment-request"
  >
    <PaymentRequestCard :request="request" />
  </BaseBubble>
</template>
