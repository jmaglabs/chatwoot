<script setup>
// Numbers of the period as tiles, each with how it moved against the days
// before. The panel's own stat cards have no comparison line; the shell is
// the same.
//   items: [{ key, label, value (as text), change (from changeOf),
//             percent (show how far it moved), before (the number of the
//             days before, as text), hints: [lines],
//             wide (a long value: a full row on phones) }]
// `tileOf` of overview.js builds one from a number of the API.
// On a phone the tiles go two a row and one left alone takes the whole row;
// from a tablet up they are a grid with as many columns as there are tiles.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { formatReportPercent } from '../../settings/reports/helpers/reportNumbers';

const props = defineProps({
  items: { type: Array, required: true },
  days: { type: Number, required: true },
});

const { t, locale } = useI18n();

const ICONS = {
  up: 'i-lucide-trending-up',
  down: 'i-lucide-trending-down',
  same: 'i-lucide-minus',
};
// Above this the move says little ("from 1 to 40"): the arrow is enough.
const LARGEST_PERCENT = 1000;

const columns = computed(() => {
  const { length } = props.items;
  if (length > 4) return 'sm:grid-cols-3 lg:grid-cols-5';
  return length === 4 ? 'sm:grid-cols-2 lg:grid-cols-4' : 'sm:grid-cols-3';
});

const toneOf = ({ good }) => {
  if (good === true) return 'text-n-teal-11';
  if (good === false) return 'text-n-ruby-11';
  return 'text-n-slate-11';
};

const percentOf = ({ percent, change }) =>
  percent && change.percent && change.percent < LARGEST_PERCENT
    ? formatReportPercent(change.percent, locale.value)
    : null;

// The move in words, for who does not see the arrow.
const sentenceOf = item => {
  const { direction } = item.change;
  const percent = percentOf(item);
  const { days } = props;
  if (direction === 'same') return t('SOCIAL_OVERVIEW.CHANGE.SAME', { days });
  if (direction === 'up') {
    return percent
      ? t('SOCIAL_OVERVIEW.CHANGE.UP', { percent, days })
      : t('SOCIAL_OVERVIEW.CHANGE.MORE', { days });
  }
  return percent
    ? t('SOCIAL_OVERVIEW.CHANGE.DOWN', { percent, days })
    : t('SOCIAL_OVERVIEW.CHANGE.LESS', { days });
};

const tiles = computed(() =>
  props.items.map(item => ({
    ...item,
    move: item.change && {
      icon: ICONS[item.change.direction],
      tone: toneOf(item.change),
      percent: percentOf(item),
      sentence: sentenceOf(item),
    },
  }))
);
</script>

<template>
  <dl class="flex flex-wrap gap-3 m-0 sm:grid" :class="columns">
    <div
      v-for="tile in tiles"
      :key="tile.key"
      class="flex flex-col min-w-0 gap-1 p-3 grow rounded-xl bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
      :class="tile.wide ? 'basis-full' : 'basis-[40%]'"
      :data-stat="tile.key"
    >
      <dt class="text-sm break-words text-n-slate-11">{{ tile.label }}</dt>
      <dd
        class="m-0 text-xl font-semibold break-words sm:text-2xl tabular-nums text-n-slate-12"
      >
        {{ tile.value }}
      </dd>
      <dd
        v-if="tile.move || tile.before"
        class="flex flex-wrap items-center m-0 text-xs gap-x-1.5 gap-y-0.5 text-n-slate-11"
      >
        <span
          v-if="tile.move"
          class="inline-flex items-center gap-1 font-medium"
          :class="tile.move.tone"
          :title="tile.move.sentence"
          data-stat-move
        >
          <span
            class="flex-shrink-0 size-3.5"
            :class="tile.move.icon"
            aria-hidden="true"
          />
          <span v-if="tile.move.percent" aria-hidden="true">
            {{ tile.move.percent }}
          </span>
          <span class="sr-only">{{ tile.move.sentence }}</span>
        </span>
        <span v-if="tile.before" class="break-words">
          {{ t('SOCIAL_OVERVIEW.CHANGE.BEFORE', { value: tile.before }) }}
        </span>
      </dd>
      <dd
        v-for="hint in tile.hints || []"
        :key="hint"
        class="m-0 text-xs break-words text-n-slate-11"
      >
        {{ hint }}
      </dd>
    </div>
  </dl>
</template>
