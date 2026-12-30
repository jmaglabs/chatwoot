<script setup>
// A month of posts: what is out and what was made here to go out. On a phone
// each day shows only how many; the posts of the chosen day come below.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useLocale } from 'shared/composables/useLocale';

import Button from 'dashboard/components-next/button/Button.vue';
import AdPicture from '../../crm/ads/AdPicture.vue';
import PostRows from './PostRows.vue';
import PublicationPicture from './PublicationPicture.vue';
import PublicationRows from './PublicationRows.vue';
import { dayIn, formatDay, moveMonth, weeksOf } from '../calendar';
import { headlineOf } from '../googlePost';

const props = defineProps({
  posts: { type: Array, required: true },
  publications: { type: Array, default: () => [] },
  timezone: { type: String, required: true },
  isWhole: { type: Boolean, default: true }, // nothing left to read of the month
});
const emit = defineEmits(['open', 'openPublication']);
const month = defineModel('month', { type: String, required: true }); // 2026-12

const PICTURES = 2;

const { t } = useI18n();
const { resolvedLocale } = useLocale();

const today = computed(() => dayIn(Date.now() / 1000, props.timezone));
const weeks = computed(() => weeksOf(month.value));
const weekdays = computed(() =>
  weeks.value[0].map(({ day }) => ({
    day,
    short: formatDay(day, resolvedLocale.value, { weekday: 'short' }),
    narrow: formatDay(day, resolvedLocale.value, { weekday: 'narrow' }),
  }))
);
const title = computed(() =>
  formatDay(`${month.value}-01`, resolvedLocale.value, {
    month: 'long',
    year: 'numeric',
  })
);

const timeOf = publication =>
  (publication.status === 'published' && publication.published_at) ||
  publication.scheduled_at;
// Oldest first, as the day went. Each entry is a post or a publication.
const entriesByDay = computed(() => {
  const days = {};
  [
    ...props.posts.map(post => ({
      key: `post-${post.id}`,
      time: post.posted_at,
      post,
    })),
    ...props.publications.map(publication => ({
      key: `publication-${publication.id}`,
      time: timeOf(publication),
      publication,
    })),
  ]
    .sort((a, b) => a.time - b.time)
    .forEach(entry => {
      const day = dayIn(entry.time, props.timezone);
      days[day] = [...(days[day] || []), entry];
    });
  return days;
});
const STATUS_BADGES = {
  failed: ['bg-n-ruby-9', 'i-lucide-x'],
  published: ['bg-n-teal-9', 'i-lucide-check'],
};
const badgeOf = ({ status }) =>
  STATUS_BADGES[status] || ['bg-n-brand', 'i-lucide-clock'];
const entriesOf = day => entriesByDay.value[day] || [];
const of = (day, kind) =>
  entriesOf(day)
    .map(entry => entry[kind])
    .filter(Boolean);
const captionOf = ({ post, publication }) =>
  (post ? post.caption : headlineOf(publication))?.slice(0, 80) ||
  t('SOCIAL_MEDIA.POSTS.NO_CAPTION');
const open = ({ post, publication }) =>
  post ? emit('open', post) : emit('openPublication', publication);

const chosenDay = ref('');
watch(month, () => {
  chosenDay.value = '';
});
// Without a choice: the last day of the month that has posts.
const shownDay = computed(
  () =>
    chosenDay.value ||
    Object.keys(entriesByDay.value)
      .filter(day => day.startsWith(month.value))
      .sort()
      .at(-1) ||
    ''
);
const nameOf = day =>
  formatDay(day, resolvedLocale.value, {
    weekday: 'long',
    day: 'numeric',
    month: 'long',
  });
const describe = day =>
  t(
    'SOCIAL_MEDIA.POSTS.CALENDAR.DAY',
    { day: nameOf(day), count: entriesOf(day).length },
    entriesOf(day).length
  );
</script>

<template>
  <div class="flex flex-col gap-4">
    <div class="flex flex-wrap items-center gap-2">
      <Button
        type="button"
        icon="i-lucide-chevron-left"
        size="sm"
        color="slate"
        variant="faded"
        class="rtl:[&>span]:rotate-180"
        :aria-label="t('SOCIAL_MEDIA.POSTS.CALENDAR.PREVIOUS')"
        data-testid="previous-month"
        @click="month = moveMonth(month, -1)"
      />
      <h2
        class="flex-1 mb-0 text-base font-medium text-center sm:flex-none sm:min-w-44 text-n-slate-12 first-letter:uppercase"
        aria-live="polite"
        data-testid="month-title"
      >
        {{ title }}
      </h2>
      <Button
        type="button"
        icon="i-lucide-chevron-right"
        size="sm"
        color="slate"
        variant="faded"
        class="rtl:[&>span]:rotate-180"
        :aria-label="t('SOCIAL_MEDIA.POSTS.CALENDAR.NEXT')"
        data-testid="next-month"
        @click="month = moveMonth(month, 1)"
      />
      <Button
        v-if="!today.startsWith(month)"
        type="button"
        size="sm"
        color="slate"
        variant="ghost"
        :label="t('SOCIAL_MEDIA.POSTS.CALENDAR.TODAY')"
        data-testid="this-month"
        @click="month = today.slice(0, 7)"
      />
    </div>

    <div class="overflow-hidden border rounded-xl border-n-weak">
      <div class="grid grid-cols-7 bg-n-alpha-1" aria-hidden="true">
        <span
          v-for="weekday in weekdays"
          :key="weekday.day"
          class="py-2 text-xs text-center text-n-slate-11"
        >
          <span class="sm:hidden">{{ weekday.narrow }}</span>
          <span class="hidden sm:inline">{{ weekday.short }}</span>
        </span>
      </div>
      <div
        v-for="week in weeks"
        :key="week[0].day"
        class="grid grid-cols-7 border-t border-n-weak"
      >
        <div
          v-for="{ day, isInMonth } in week"
          :key="day"
          class="relative flex flex-col min-w-0 gap-1 p-1 border-n-weak [&:not(:first-child)]:border-s min-h-14 md:min-h-28 md:p-2"
          :class="{
            'bg-n-alpha-1': !isInMonth,
            'bg-n-blue-3': isInMonth && day === shownDay,
          }"
          :data-day="day"
        >
          <component
            :is="isInMonth && entriesOf(day).length ? 'button' : 'span'"
            class="flex flex-col items-center flex-1 w-full gap-1 p-0 text-xs rounded-lg md:flex-none md:flex-row md:justify-between"
            :class="isInMonth ? 'text-n-slate-12' : 'text-n-slate-10'"
            v-bind="
              isInMonth && entriesOf(day).length
                ? {
                    type: 'button',
                    'aria-label': describe(day),
                    'aria-pressed': day === shownDay,
                    'data-testid': 'calendar-day',
                  }
                : {}
            "
            @click="chosenDay = isInMonth && entriesOf(day).length ? day : ''"
          >
            <span
              class="flex items-center justify-center rounded-full size-6 tabular-nums"
              :class="{ 'bg-n-brand text-white': day === today }"
            >
              {{ Number(day.slice(8)) }}
            </span>
            <span
              v-if="isInMonth && entriesOf(day).length"
              class="px-1.5 font-medium rounded-full bg-n-alpha-2 text-n-slate-12 tabular-nums md:hidden"
            >
              {{ entriesOf(day).length }}
            </span>
          </component>
          <div v-if="isInMonth" class="flex-wrap hidden gap-1 md:flex">
            <button
              v-for="entry in entriesOf(day).slice(0, PICTURES)"
              :key="entry.key"
              type="button"
              class="relative p-0 rounded-lg shrink-0 focus-visible:outline-2 focus-visible:outline-n-brand"
              :aria-label="captionOf(entry)"
              data-testid="calendar-post"
              @click="open(entry)"
            >
              <AdPicture
                v-if="entry.post"
                :src="entry.post.thumbnail_url || ''"
                class="rounded-lg size-10"
              />
              <template v-else>
                <PublicationPicture
                  :publication="entry.publication"
                  class="size-10"
                />
                <span
                  class="absolute flex items-center justify-center text-white rounded-full size-4 -top-1 -end-1"
                  :class="badgeOf(entry.publication)[0]"
                >
                  <span class="size-3" :class="badgeOf(entry.publication)[1]" />
                </span>
              </template>
            </button>
            <button
              v-if="entriesOf(day).length > PICTURES"
              type="button"
              class="p-0 text-xs rounded-lg text-n-slate-11 hover:text-n-slate-12"
              :aria-label="describe(day)"
              data-testid="calendar-more"
              @click="chosenDay = day"
            >
              {{
                t('SOCIAL_MEDIA.POSTS.CALENDAR.MORE', {
                  count: entriesOf(day).length - PICTURES,
                })
              }}
            </button>
          </div>
        </div>
      </div>
    </div>

    <section v-if="shownDay" class="flex flex-col gap-1">
      <h3
        class="mb-0 text-sm font-medium text-n-slate-12 first-letter:uppercase"
        data-testid="day-title"
      >
        {{ nameOf(shownDay) }}
      </h3>
      <PublicationRows
        v-if="of(shownDay, 'publication').length"
        :publications="of(shownDay, 'publication')"
        :timezone="timezone"
        @open="emit('openPublication', $event)"
      />
      <PostRows
        v-if="of(shownDay, 'post').length"
        :posts="of(shownDay, 'post')"
        @open="emit('open', $event)"
      />
    </section>
    <p
      v-else-if="isWhole"
      class="py-6 mb-0 text-sm text-center text-n-slate-11"
    >
      {{ t('SOCIAL_MEDIA.POSTS.CALENDAR.MONTH_EMPTY') }}
    </p>
  </div>
</template>
