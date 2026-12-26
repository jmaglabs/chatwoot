<script setup>
import { computed, onMounted, onUnmounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import BackgroundWorksAPI from 'dashboard/api/backgroundWorks';
import NextButton from 'dashboard/components-next/button/Button.vue';
import {
  isRunning,
  workLink,
  workName,
  workPercent,
  workText,
} from '../helpers/backgroundWork';

// "Andamento", at the top of the Visão geral: what is going on in the
// background (readings and analyses of the AI, imports, exports) and how far it
// got. What a person asked the AI for stays after it ends, until it is closed.
// Nothing to show: no card. Stops asking when the person sees none of these.
const RUNNING_MS = 5000;
const IDLE_MS = 60000;
const DISMISSED_KEY = 'background-work-dismissed';
const DISMISSED_LIMIT = 20;

const { t, locale } = useI18n();
const { accountScopedRoute } = useAccount();

const readDismissed = () => {
  try {
    const keys = JSON.parse(localStorage.getItem(DISMISSED_KEY));
    return Array.isArray(keys) ? keys : [];
  } catch {
    return [];
  }
};

const works = ref([]);
const dismissed = ref(readDismissed());
let timer = null;
let isGone = false;

const number = value =>
  Number(value).toLocaleString(String(locale.value).replace('_', '-'));

const items = computed(() =>
  works.value
    .filter(item => isRunning(item) || !dismissed.value.includes(item.key))
    .map(item => ({
      key: item.key,
      state: item.state,
      running: isRunning(item),
      name: workName(t, item),
      text: workText(t, item, number),
      failed: item.failed
        ? t('INBOX.WORK.FAILED', { count: number(item.failed) })
        : '',
      percent: isRunning(item) ? workPercent(item) : null,
      link: workLink(t, item, accountScopedRoute),
    }))
);

const ICONS = {
  running:
    'i-lucide-loader-circle animate-spin motion-reduce:animate-none text-n-blue-11',
  done: 'i-lucide-circle-check text-n-teal-11',
  stopped: 'i-lucide-triangle-alert text-n-amber-11',
  cancelled: 'i-lucide-circle-x text-n-slate-11',
};

const load = async () => {
  clearTimeout(timer);
  let isAvailable = true;
  // A tab in the background asks again when the person comes back to it.
  if (document.hidden) return;
  try {
    const { data } = await BackgroundWorksAPI.get();
    works.value = data.items || [];
    isAvailable = data.available;
  } catch {
    // The network: what is on screen stays, and it asks again.
  }
  if (!isAvailable) document.removeEventListener('visibilitychange', load);
  if (isGone || !isAvailable) return;
  clearTimeout(timer);
  timer = setTimeout(load, works.value.some(isRunning) ? RUNNING_MS : IDLE_MS);
};

const dismiss = key => {
  dismissed.value = [key, ...dismissed.value].slice(0, DISMISSED_LIMIT);
  localStorage.setItem(DISMISSED_KEY, JSON.stringify(dismissed.value));
};

onMounted(() => {
  document.addEventListener('visibilitychange', load);
  load();
});
onUnmounted(() => {
  isGone = true;
  clearTimeout(timer);
  document.removeEventListener('visibilitychange', load);
});
</script>

<template>
  <section
    v-if="items.length"
    class="flex flex-col px-1 pt-2 pb-1"
    data-background-work
  >
    <h2 class="px-1 m-0 text-xs font-medium break-words text-n-slate-10">
      {{ $t('INBOX.WORK.TITLE') }}
    </h2>
    <ul class="flex flex-col gap-1.5 p-0 pt-1.5 m-0 list-none">
      <li
        v-for="item in items"
        :key="item.key"
        :data-work="item.key"
        :data-state="item.state"
        class="flex flex-col min-w-0 gap-2 px-3 py-2.5 rounded-lg outline outline-1 outline-n-container bg-n-solid-2"
      >
        <div class="flex items-start min-w-0 gap-2">
          <span
            aria-hidden="true"
            class="flex-shrink-0 mt-0.5 size-4"
            :class="ICONS[item.state]"
          />
          <div
            class="flex flex-wrap items-baseline justify-between flex-1 min-w-0 gap-x-3 gap-y-0.5"
          >
            <div class="flex flex-col min-w-0">
              <span class="text-sm font-medium break-words text-n-slate-12">
                {{ item.name }}
              </span>
              <span class="text-xs break-words tabular-nums text-n-slate-11">
                {{ item.text }}
                <template v-if="item.failed">
                  <span aria-hidden="true" class="me-1">·</span>
                  <span class="inline-block">{{ item.failed }}</span>
                </template>
              </span>
            </div>
            <router-link
              :to="item.link.to"
              class="text-xs font-medium break-words text-n-blue-11 hover:underline"
            >
              {{ item.link.label }}
            </router-link>
          </div>
          <span
            v-if="item.percent !== null"
            class="flex-shrink-0 text-xs font-medium leading-5 tabular-nums text-n-slate-12"
            data-work-percent
          >
            {{ $t('INBOX.WORK.PERCENT', { value: item.percent }) }}
          </span>
          <NextButton
            v-if="!item.running"
            icon="i-lucide-x"
            slate
            xs
            ghost
            class="flex-shrink-0"
            data-work-dismiss
            :aria-label="$t('INBOX.WORK.DISMISS', { name: item.name })"
            :title="$t('INBOX.WORK.DISMISS', { name: item.name })"
            @click="dismiss(item.key)"
          />
        </div>
        <div
          v-if="item.percent !== null"
          class="w-full h-1.5 overflow-hidden rounded-full bg-n-slate-4"
          role="progressbar"
          :aria-valuenow="item.percent"
          aria-valuemin="0"
          aria-valuemax="100"
          :aria-label="item.name"
        >
          <div
            class="h-full rounded-full bg-n-blue-9 transition-[width] motion-reduce:transition-none"
            :style="{ width: `${item.percent}%` }"
          />
        </div>
      </li>
    </ul>
  </section>
</template>
