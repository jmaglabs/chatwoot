<script setup>
defineProps({
  method: { type: String, required: true },
});

const COLORS = {
  get: 'bg-n-teal-3 text-n-teal-11',
  post: 'bg-n-blue-3 text-n-blue-11',
  put: 'bg-n-amber-3 text-n-amber-11',
  patch: 'bg-n-amber-3 text-n-amber-11',
  delete: 'bg-n-ruby-3 text-n-ruby-11',
};
</script>

<template>
  <span
    class="inline-flex items-center justify-center shrink-0 w-14 h-5 rounded-md font-mono text-[11px] font-semibold uppercase"
    :class="COLORS[method]"
  >
    {{ method }}
  </span>
</template>
