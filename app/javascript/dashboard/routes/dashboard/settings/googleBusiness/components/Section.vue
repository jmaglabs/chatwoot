<script setup>
defineProps({
  title: { type: String, required: true },
  description: { type: String, default: '' },
});
</script>

<template>
  <section
    class="flex flex-col min-w-0 gap-4 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
  >
    <div class="flex flex-col min-w-0 gap-1">
      <h3 class="mb-0 break-words text-heading-2 text-n-slate-12">
        {{ title }}
      </h3>
      <p
        v-if="description"
        class="mb-0 break-words text-body-main text-n-slate-11"
      >
        {{ description }}
      </p>
    </div>
    <slot />
  </section>
</template>
