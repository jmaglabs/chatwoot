<script setup>
// A month of posts. On a phone each day shows only how many; the posts of the
// chosen day come below.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useLocale } from 'shared/composables/useLocale';

import Button from 'dashboard/components-next/button/Button.vue';
import AdPicture from '../../crm/ads/AdPicture.vue';
import PostRows from './PostRows.vue';
import { dayIn, formatDay, moveMonth, weeksOf } from '../calendar';

const props = defineProps({
  posts: { type: Array, required: true }, // newest first
  timezone: { type: String, required: true },
  isWhole: { type: Boolean, default: true }, // nothing left to read of the month
});
const emit = defineEmits(['open']);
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

// Oldest first, as the day went.
const postsByDay = computed(() => {
  const days = {};
  [...props.posts].reverse().forEach(post => {
    const day = dayIn(post.posted_at, props.timezone);
    days[day] = [...(days[day] || []), post];
  });
  return days;
});
const postsOf = day => postsByDay.value[day] || [];

const chosenDay = ref('');
watch(month, () => {
  chosenDay.value = '';
});
// Without a choice: the last day of the month that has posts.
const shownDay = computed(
  () =>
    chosenDay.value ||
    Object.keys(postsByDay.value)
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
    { day: nameOf(day), count: postsOf(day).length },
    postsOf(day).length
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
            :is="isInMonth && postsOf(day).length ? 'button' : 'span'"
            class="flex flex-col items-center flex-1 w-full gap-1 p-0 text-xs rounded-lg md:flex-none md:flex-row md:justify-between"
            :class="isInMonth ? 'text-n-slate-12' : 'text-n-slate-10'"
            v-bind="
              isInMonth && postsOf(day).length
                ? {
                    type: 'button',
                    'aria-label': describe(day),
                    'aria-pressed': day === shownDay,
                    'data-testid': 'calendar-day',
                  }
                : {}
            "
            @click="chosenDay = isInMonth && postsOf(day).length ? day : ''"
          >
            <span
              class="flex items-center justify-center rounded-full size-6 tabular-nums"
              :class="{ 'bg-n-brand text-white': day === today }"
            >
              {{ Number(day.slice(8)) }}
            </span>
            <span
              v-if="isInMonth && postsOf(day).length"
              class="px-1.5 font-medium rounded-full bg-n-alpha-2 text-n-slate-12 tabular-nums md:hidden"
            >
              {{ postsOf(day).length }}
            </span>
          </component>
          <div v-if="isInMonth" class="flex-wrap hidden gap-1 md:flex">
            <button
              v-for="post in postsOf(day).slice(0, PICTURES)"
              :key="post.id"
              type="button"
              class="p-0 rounded-lg shrink-0 focus-visible:outline-2 focus-visible:outline-n-brand"
              :aria-label="
                post.caption?.slice(0, 80) || t('SOCIAL_MEDIA.POSTS.NO_CAPTION')
              "
              data-testid="calendar-post"
              @click="emit('open', post)"
            >
              <AdPicture
                :src="post.thumbnail_url || ''"
                class="rounded-lg size-10"
              />
            </button>
            <button
              v-if="postsOf(day).length > PICTURES"
              type="button"
              class="p-0 text-xs rounded-lg text-n-slate-11 hover:text-n-slate-12"
              :aria-label="describe(day)"
              data-testid="calendar-more"
              @click="chosenDay = day"
            >
              {{
                t('SOCIAL_MEDIA.POSTS.CALENDAR.MORE', {
                  count: postsOf(day).length - PICTURES,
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
      <PostRows :posts="postsOf(shownDay)" @open="emit('open', $event)" />
    </section>
    <p
      v-else-if="isWhole"
      class="py-6 mb-0 text-sm text-center text-n-slate-11"
    >
      {{ t('SOCIAL_MEDIA.POSTS.CALENDAR.MONTH_EMPTY') }}
    </p>
  </div>
</template>
