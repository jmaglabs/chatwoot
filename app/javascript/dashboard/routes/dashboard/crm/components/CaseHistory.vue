<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';

// Every step of a case: what the team decided, what the AI told the customer
// and whether it arrived, and what the customer answered.
defineProps({ events: { type: Array, required: true } });

const { t, locale } = useI18n();

const STATUS_CLASSES = {
  pending: 'bg-n-amber-3 text-n-amber-11',
  queued: 'bg-n-amber-3 text-n-amber-11',
  sent: 'bg-n-teal-3 text-n-teal-11',
  partial: 'bg-n-ruby-3 text-n-ruby-11',
  not_sent: 'bg-n-ruby-3 text-n-ruby-11',
};

const dateFormat = computed(
  () =>
    new Intl.DateTimeFormat(locale.value.replace('_', '-'), {
      dateStyle: 'short',
      timeStyle: 'short',
    })
);
const formatDate = value => dateFormat.value.format(new Date(value));

const byline = event =>
  [event.user_name, formatDate(event.created_at)].filter(Boolean).join(' · ');
</script>

<template>
  <ol class="flex flex-col gap-5 m-0 list-none">
    <li
      v-for="event in events"
      :key="event.id"
      data-testid="case-event"
      class="flex flex-col min-w-0 gap-1"
    >
      <div class="flex flex-wrap items-center gap-x-2 gap-y-1">
        <span class="text-sm font-medium break-words text-n-slate-12">
          {{ t(`CRM_CASES.HISTORY.KINDS.${event.kind.toUpperCase()}`) }}
        </span>
        <span
          v-if="event.delivery_status"
          data-testid="case-event-delivery"
          class="px-2 py-0.5 text-xs font-medium rounded-md"
          :class="STATUS_CLASSES[event.delivery_status]"
        >
          {{
            t(
              `CRM_CASES.HISTORY.DELIVERY.${event.delivery_status.toUpperCase()}`
            )
          }}
        </span>
      </div>
      <span class="text-xs break-words text-n-slate-11">
        {{ byline(event) }}
      </span>
      <p
        v-if="event.content"
        class="mb-0 text-sm whitespace-pre-wrap break-words text-n-slate-12"
      >
        {{ event.content }}
      </p>
      <div
        v-if="event.customer_text"
        class="flex flex-col gap-1 px-3 py-2 mt-1 rounded-lg bg-n-alpha-2"
      >
        <span class="text-xs text-n-slate-11">
          {{ t('CRM_CASES.HISTORY.CUSTOMER_TEXT') }}
        </span>
        <p class="mb-0 text-sm whitespace-pre-wrap break-words text-n-slate-12">
          {{ event.customer_text }}
        </p>
      </div>
      <p
        v-if="event.delivery_message"
        class="mb-0 text-sm break-words text-n-ruby-11"
      >
        {{ event.delivery_message }}
      </p>
      <p
        v-else-if="event.scheduled_at"
        class="mb-0 text-xs break-words text-n-slate-11"
      >
        {{
          t('CRM_CASES.HISTORY.SCHEDULED', {
            date: formatDate(event.scheduled_at),
          })
        }}
      </p>
    </li>
  </ol>
</template>
