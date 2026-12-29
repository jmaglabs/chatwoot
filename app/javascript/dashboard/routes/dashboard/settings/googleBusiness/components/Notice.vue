<script setup>
defineProps({
  tone: { type: String, default: 'amber' },
});

const TONES = {
  teal: 'bg-n-teal-3 text-n-teal-12',
  amber: 'bg-n-amber-3 text-n-amber-12',
  ruby: 'bg-n-ruby-3 text-n-ruby-12',
};
</script>

<template>
  <p
    class="min-w-0 px-4 py-3 mb-0 break-words rounded-xl text-body-main"
    :class="TONES[tone]"
    :role="tone === 'ruby' ? 'alert' : 'status'"
  >
    <slot />
  </p>
</template>
