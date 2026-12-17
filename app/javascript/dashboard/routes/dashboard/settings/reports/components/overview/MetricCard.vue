<script setup>
import Spinner from 'shared/components/Spinner.vue';

defineProps({
  header: {
    type: String,
    default: '',
  },
  isLoading: {
    type: Boolean,
    default: false,
  },
  loadingMessage: {
    type: String,
    default: '',
  },
});
</script>

<template>
  <div
    class="flex flex-col min-w-0 max-w-full m-0.5 px-4 sm:px-6 py-5 rounded-xl flex-grow text-n-slate-12 shadow outline-1 outline outline-n-container bg-n-solid-2 min-h-[10rem]"
  >
    <!-- Title and controls share a row while they fit and wrap on phones. -->
    <div
      class="card-header flex flex-wrap items-center justify-between w-full mb-6 gap-x-4 gap-y-2"
    >
      <slot name="header">
        <div class="flex flex-row items-center min-w-0 gap-2">
          <h5 class="mb-0 text-n-slate-12 font-medium text-lg break-words">
            {{ header }}
          </h5>
          <span
            class="flex flex-row items-center flex-shrink-0 py-0.5 px-2 rounded bg-n-teal-3 text-xs whitespace-nowrap"
          >
            <span
              class="bg-n-teal-9 h-1 w-1 rounded-full mr-1 rtl:mr-0 rtl:ml-0"
            />
            <span class="text-xs text-n-teal-11">
              {{ $t('OVERVIEW_REPORTS.LIVE') }}
            </span>
          </span>
        </div>
        <div
          class="flex flex-row flex-wrap items-center justify-end gap-2 max-w-full"
        >
          <slot name="control" />
        </div>
      </slot>
    </div>
    <!-- Metrics keep one row while their labels fit whole; on phones they wrap. -->
    <div
      v-if="!isLoading"
      class="card-body max-w-full w-full ml-auto mr-auto justify-between flex flex-wrap gap-x-4 gap-y-2 md:gap-x-2"
    >
      <slot />
    </div>
    <div
      v-else-if="isLoading"
      class="items-center flex text-base justify-center px-12 py-6"
    >
      <Spinner />
      <span class="text-n-slate-11">
        {{ loadingMessage }}
      </span>
    </div>
  </div>
</template>
