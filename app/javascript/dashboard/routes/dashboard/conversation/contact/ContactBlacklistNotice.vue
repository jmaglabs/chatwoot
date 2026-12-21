<script setup>
defineProps({
  message: { type: String, required: true },
});
</script>

<template>
  <p
    role="status"
    class="flex items-start gap-1.5 px-3 py-2 mb-0 rounded-lg bg-n-ruby-3 text-n-ruby-11 text-xs break-words min-w-0"
    data-testid="contact-blacklist-notice"
  >
    <span
      class="i-lucide-shield-ban size-3.5 flex-shrink-0 mt-px"
      aria-hidden="true"
    />
    <span class="min-w-0">{{ message }}</span>
  </p>
</template>
