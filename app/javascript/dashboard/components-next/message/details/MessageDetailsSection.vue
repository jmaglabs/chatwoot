<script setup>
import { ref, useId } from 'vue';
import { useI18n } from 'vue-i18n';
import Icon from 'dashboard/components-next/icon/Icon.vue';

// One block of "Ver detalhes da mensagem" that opens and closes from its
// header. The content stays in the page when closed (v-show), so copy buttons
// and tests still find it.
const props = defineProps({
  title: { type: String, required: true },
  icon: { type: String, default: '' },
  defaultOpen: { type: Boolean, default: true },
  testId: { type: String, default: '' },
});

const { t } = useI18n();
const isOpen = ref(props.defaultOpen);
const contentId = `message-details-section-${useId()}`;
</script>

<template>
  <section
    class="min-w-0 border rounded-xl border-n-weak bg-n-alpha-1"
    :data-test-id="testId || undefined"
    :data-open="isOpen"
  >
    <button
      type="button"
      class="flex items-center w-full min-w-0 gap-2 px-3 py-2.5 text-start rounded-xl hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
      :aria-expanded="isOpen"
      :aria-controls="contentId"
      :title="
        isOpen
          ? t('MESSAGE_DETAILS.COLLAPSE_SECTION', { section: title })
          : t('MESSAGE_DETAILS.EXPAND_SECTION', { section: title })
      "
      :data-test-id="testId ? `${testId}-toggle` : undefined"
      @click="isOpen = !isOpen"
    >
      <Icon
        v-if="icon"
        :icon="icon"
        class="flex-shrink-0 size-4 text-n-slate-11"
      />
      <h4
        class="flex-1 min-w-0 m-0 text-sm font-semibold break-words text-n-slate-12"
      >
        {{ title }}
      </h4>
      <slot name="badge" />
      <Icon
        icon="i-lucide-chevron-down"
        class="flex-shrink-0 transition-transform duration-150 size-4 text-n-slate-11"
        :class="{ '-rotate-180': isOpen }"
      />
    </button>
    <div
      v-show="isOpen"
      :id="contentId"
      class="flex flex-col min-w-0 gap-3 px-3 pt-1 pb-3"
    >
      <slot />
    </div>
  </section>
</template>
