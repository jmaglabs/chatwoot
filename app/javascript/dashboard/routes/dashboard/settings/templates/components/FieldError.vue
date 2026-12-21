<script setup>
defineProps({
  message: { type: String, default: '' },
});
</script>

<template>
  <p
    v-if="message"
    class="mt-1 mb-0 text-sm break-words text-n-ruby-11"
    role="alert"
    data-field-error
  >
    {{ message }}
  </p>
</template>
