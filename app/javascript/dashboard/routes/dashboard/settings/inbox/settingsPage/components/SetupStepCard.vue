<script setup>
import { computed, useId } from 'vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';

// One step of a step-by-step setup. A blocked step shows only its title and
// the reason; the others open and close, with an optional action (a switch)
// always at hand beside the title.
const props = defineProps({
  number: { type: Number, required: true },
  title: { type: String, required: true },
  state: {
    type: String,
    required: true,
    validator: value =>
      ['done', 'now', 'later', 'blocked', 'optional', 'problem'].includes(
        value
      ),
  },
  statusText: { type: String, required: true },
});

const isOpen = defineModel('open', { type: Boolean, default: false });

const STATE_STYLES = {
  done: { icon: 'i-lucide-circle-check', color: 'text-n-teal-11' },
  now: { icon: 'i-lucide-circle-play', color: 'text-n-blue-11' },
  later: { icon: 'i-lucide-clock', color: 'text-n-slate-11' },
  blocked: { icon: 'i-lucide-lock', color: 'text-n-slate-11' },
  optional: { icon: 'i-lucide-circle-plus', color: 'text-n-slate-11' },
  problem: { icon: 'i-lucide-triangle-alert', color: 'text-n-ruby-11' },
};

const uid = useId();
const contentId = `setup-step-content-${uid}`;
const titleId = `setup-step-title-${uid}`;

const isBlocked = computed(() => props.state === 'blocked');
const isExpanded = computed(() => isOpen.value && !isBlocked.value);
const style = computed(() => STATE_STYLES[props.state]);
const headerAttrs = computed(() =>
  isBlocked.value
    ? {}
    : {
        type: 'button',
        'aria-expanded': isExpanded.value,
        'aria-controls': contentId,
      }
);

const toggle = () => {
  if (!isBlocked.value) isOpen.value = !isOpen.value;
};
</script>

<template>
  <li
    class="rounded-xl border list-none"
    :class="state === 'now' ? 'border-n-brand' : 'border-n-weak'"
    :data-state="state"
  >
    <div class="flex items-center">
      <h3 class="flex-1 min-w-0 m-0">
        <component
          :is="isBlocked ? 'div' : 'button'"
          v-bind="headerAttrs"
          class="flex items-center w-full gap-3 p-4 text-start rounded-xl outline-none"
          :class="{
            'hover:bg-n-alpha-1 focus-visible:ring-2 focus-visible:ring-n-brand':
              !isBlocked,
          }"
          data-test-id="setup-step-header"
          @click="toggle"
        >
          <span
            class="flex flex-col flex-1 min-w-0 gap-x-4 gap-y-1 sm:flex-row sm:flex-wrap sm:items-center"
          >
            <span
              :id="titleId"
              class="text-base font-medium break-words"
              :class="isBlocked ? 'text-n-slate-11' : 'text-n-slate-12'"
            >
              {{ `${number}. ${title}` }}
            </span>
            <span
              class="flex items-start max-w-full gap-1.5 text-sm font-normal"
              :class="style.color"
              data-test-id="setup-step-status"
            >
              <Icon
                :icon="style.icon"
                class="flex-shrink-0 mt-0.5 size-4"
                aria-hidden="true"
              />
              <span class="min-w-0 break-words">{{ statusText }}</span>
            </span>
          </span>
          <Icon
            v-if="!isBlocked"
            icon="i-lucide-chevron-down"
            class="flex-shrink-0 transition-transform duration-200 size-4 text-n-slate-11 motion-reduce:transition-none"
            :class="{ 'rotate-180': isExpanded }"
            aria-hidden="true"
          />
        </component>
      </h3>
      <div
        v-if="!isBlocked && $slots.action"
        class="flex flex-shrink-0 ltr:pr-4 rtl:pl-4 empty:hidden"
      >
        <slot name="action" :title-id="titleId" />
      </div>
    </div>
    <div
      v-if="!isBlocked"
      v-show="isExpanded"
      :id="contentId"
      class="flex flex-col items-start gap-3 px-4 pb-4 text-sm break-words text-n-slate-11"
      data-test-id="setup-step-content"
    >
      <slot />
    </div>
  </li>
</template>
