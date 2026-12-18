<script setup>
import { onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useLocale } from 'shared/composables/useLocale';
import InboxHealthAPI from 'dashboard/api/inboxHealth';

// What Meta warned about this WhatsApp account (blocks, limits, templates).
// Hidden when there is nothing to show; the texts come ready from the server.
const props = defineProps({
  inboxId: {
    type: Number,
    required: true,
  },
});

const { t } = useI18n();
const { resolvedLocale } = useLocale();

const notices = ref([]);

const formatDate = value =>
  new Intl.DateTimeFormat(resolvedLocale.value, {
    dateStyle: 'short',
    timeStyle: 'short',
  }).format(new Date(value));

onMounted(async () => {
  try {
    const { data } = await InboxHealthAPI.getWhatsappNotices(props.inboxId);
    notices.value = data.payload;
  } catch (_) {
    notices.value = [];
  }
});
</script>

<template>
  <section v-if="notices.length" data-testid="whatsapp-account-notices">
    <h3 class="mb-3 text-heading-4 text-n-slate-12">
      {{ t('INBOX_MGMT.ACCOUNT_HEALTH.NOTICES_TITLE') }}
    </h3>
    <ul class="flex flex-col gap-2 p-0 m-0 list-none">
      <li
        v-for="notice in notices"
        :key="notice.id"
        class="flex flex-col gap-1 p-4 rounded-lg border border-n-weak bg-n-solid-1 break-words"
      >
        <span class="text-body-main font-medium text-n-slate-12">
          {{ notice.title }}
        </span>
        <span class="text-body-main text-n-slate-11">{{ notice.body }}</span>
        <time class="text-label-small text-n-slate-10">
          {{ formatDate(notice.occurred_at) }}
        </time>
      </li>
    </ul>
  </section>
</template>
