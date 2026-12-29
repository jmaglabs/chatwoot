<script setup>
// The tab row of Atendimento on a narrow phone: when the tabs do not fit, the
// row scrolls sideways and a faded edge with an arrow shows that there is more
// (the last tab no longer sits cut at the border). The active tab is brought
// into view, clear of the arrows (scroll-px-9 is their width).
import { computed, nextTick, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useResizeObserver } from '@vueuse/core';

const props = defineProps({
  activeIndex: { type: Number, default: 0 },
});

const { t } = useI18n();
const scroller = ref(null);
const moreBefore = ref(false);
const moreAfter = ref(false);

const update = () => {
  const el = scroller.value;
  if (!el) return;
  const max = el.scrollWidth - el.clientWidth;
  const position = Math.abs(el.scrollLeft);
  moreBefore.value = max > 1 && position > 1;
  moreAfter.value = max > 1 && position < max - 1;
};

const showActive = () => {
  const tab = scroller.value?.querySelectorAll('button')[props.activeIndex];
  tab?.scrollIntoView?.({ block: 'nearest', inline: 'nearest' });
  update();
};

const scrollStep = direction => {
  scroller.value?.scrollBy?.({ left: direction * 120, behavior: 'smooth' });
};

// The row keeps its width when the tabs grow (counts load after the first
// paint), so the tabs themselves are watched too, or the arrow never shows.
// Growing tabs can push the active one out of view (a later tab such as
// Pendências), so it is brought back; scrolling by hand resizes nothing.
const tabsRow = computed(() => scroller.value?.firstElementChild || null);
useResizeObserver(scroller, update);
useResizeObserver(tabsRow, showActive);
onMounted(() => nextTick(showActive));
watch(
  () => props.activeIndex,
  () => nextTick(showActive)
);
</script>

<template>
  <div class="relative max-w-full min-w-0">
    <div
      ref="scroller"
      data-testid="attendance-tabs-scroller"
      class="max-w-full overflow-x-auto scroll-px-9 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden [&_button]:px-2.5 sm:[&_button]:px-4"
      @scroll="update"
    >
      <slot />
    </div>
    <button
      v-if="moreBefore"
      type="button"
      tabindex="-1"
      data-testid="attendance-tabs-before"
      :aria-label="t('CRM_ATTENDANCE.TABS_SCROLL.BEFORE')"
      class="absolute inset-y-0 z-20 flex items-center w-9 p-0 border-0 ltr:left-0 rtl:right-0 ltr:justify-start rtl:justify-end ltr:bg-gradient-to-r rtl:bg-gradient-to-l from-n-surface-1 from-50% to-transparent text-n-slate-11 hover:text-n-slate-12"
      @click="scrollStep(-1)"
    >
      <span class="i-lucide-chevron-left size-4 rtl:rotate-180" />
    </button>
    <button
      v-if="moreAfter"
      type="button"
      tabindex="-1"
      data-testid="attendance-tabs-after"
      :aria-label="t('CRM_ATTENDANCE.TABS_SCROLL.AFTER')"
      class="absolute inset-y-0 z-20 flex items-center w-9 p-0 border-0 ltr:right-0 rtl:left-0 ltr:justify-end rtl:justify-start ltr:bg-gradient-to-l rtl:bg-gradient-to-r from-n-surface-1 from-50% to-transparent text-n-slate-11 hover:text-n-slate-12"
      @click="scrollStep(1)"
    >
      <span class="i-lucide-chevron-right size-4 rtl:rotate-180" />
    </button>
  </div>
</template>
