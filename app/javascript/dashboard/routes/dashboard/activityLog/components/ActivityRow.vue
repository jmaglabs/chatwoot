<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';

// One line of the activity log: who, what and where. `item` comes from
// useActivityText().describe(event).
const props = defineProps({
  item: { type: Object, required: true },
});

const { t, locale } = useI18n();

const time = computed(() =>
  new Intl.DateTimeFormat(locale.value.replace('_', '-'), {
    timeStyle: 'short',
  }).format(new Date(props.item.at))
);
</script>

<template>
  <li class="flex items-start gap-3 px-4 py-3" data-testid="activity-row">
    <span
      class="flex items-center justify-center rounded-lg size-8 shrink-0"
      :class="
        item.failed
          ? 'bg-n-ruby-3 text-n-ruby-11'
          : 'bg-n-alpha-2 text-n-slate-11'
      "
    >
      <span :class="item.icon" class="size-4" aria-hidden="true" />
    </span>
    <div class="flex flex-col flex-1 min-w-0 gap-0.5">
      <p
        v-if="item.name || item.tag"
        class="flex flex-wrap items-center min-w-0 m-0 text-xs gap-x-1.5 gap-y-0.5 text-n-slate-11"
      >
        <span
          v-if="item.name"
          class="min-w-0 font-medium break-words text-n-slate-12"
          data-testid="activity-actor"
        >
          {{ item.name }}
        </span>
        <span
          v-if="item.tag"
          class="px-1.5 rounded-md bg-n-alpha-2 text-n-slate-11"
        >
          {{ item.tag }}
        </span>
      </p>
      <component
        :is="item.link ? 'RouterLink' : 'span'"
        :to="item.link || undefined"
        class="text-sm break-words text-n-slate-12"
        :class="{ 'hover:underline': item.link }"
        data-testid="activity-title"
      >
        {{ item.title }}
      </component>
      <span
        v-if="item.details.length"
        class="text-xs break-words text-n-slate-11"
        data-testid="activity-details"
      >
        {{ item.details.join(' · ') }}
      </span>
      <RouterLink
        v-if="item.ratings"
        :to="item.ratings"
        class="self-start text-sm font-medium text-n-blue-11 hover:underline"
        data-testid="activity-ratings"
      >
        {{ t('ACTIVITY_LOG.RATED.SEE') }}
      </RouterLink>
      <RouterLink
        v-if="item.proposal"
        :to="item.proposal"
        class="self-start text-sm font-medium text-n-blue-11 hover:underline"
        data-testid="activity-proposal"
      >
        {{ t('ACTIVITY_LOG.SEE_PROPOSAL') }}
      </RouterLink>
    </div>
    <time
      :datetime="item.at"
      class="text-xs shrink-0 tabular-nums text-n-slate-11"
    >
      {{ time }}
    </time>
  </li>
</template>
