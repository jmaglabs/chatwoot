<script setup>
// Renderless: keeps the count of Google Business > Avaliações up to date and
// tells about new negative reviews. The server sends the event only to who may
// see the reviews.
import { watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useEmitter } from 'dashboard/composables/emitter';
import { useStore } from 'dashboard/composables/store';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { GOOGLE_REVIEWS_ROUTE } from './googleBusiness.routes';

const { t } = useI18n();
const store = useStore();
const { accountId, accountScopedRoute } = useAccount();

const refresh = () => store.dispatch('googleBusinessReviews/fetchSummary');

const onUpdated = ({ negative } = {}) => {
  refresh();
  if (!negative) return;

  const { count, rating, profile_title: profile } = negative;
  const message =
    count > 1
      ? t('GOOGLE_BUSINESS.REVIEWS.TOAST_MANY', { count })
      : t('GOOGLE_BUSINESS.REVIEWS.TOAST', { rating, profile }, rating);
  useAlert(message, {
    type: 'link',
    to: accountScopedRoute(GOOGLE_REVIEWS_ROUTE, undefined, {
      rating: 'negative',
      status: 'awaiting',
    }),
    message: t('GOOGLE_BUSINESS.REVIEWS.TOAST_ACTION'),
    duration: 8000,
  });
};

watch(accountId, id => id && refresh(), { immediate: true });
useEmitter(BUS_EVENTS.GOOGLE_BUSINESS_REVIEWS_UPDATED, onUpdated);
useEmitter(BUS_EVENTS.WEBSOCKET_RECONNECT, refresh);
</script>

<template>
  <span class="hidden" />
</template>
