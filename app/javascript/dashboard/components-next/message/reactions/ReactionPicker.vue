<script setup>
import { computed, defineAsyncComponent, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { quickReactions } from './constants';

const props = defineProps({
  // The emoji the company has on the message now. Choosing it again removes it.
  current: { type: String, default: '' },
  // The emojis the channel takes. Empty: any.
  allowed: { type: Array, default: () => [] },
});

const emit = defineEmits(['select', 'expand']);

const EmojiIconPicker = defineAsyncComponent(
  () =>
    import('dashboard/components-next/emoji-icon-picker/EmojiIconPicker.vue')
);

const { t } = useI18n();
const isExpanded = ref(false);

// One chosen in the full list goes first, so it can also be removed here.
const options = computed(() => {
  const quick = quickReactions(props.allowed);
  return props.current && !quick.includes(props.current)
    ? [props.current, ...quick.slice(0, -1)]
    : quick;
});

const label = emoji =>
  emoji === props.current
    ? t('CONVERSATION.REACTIONS.REMOVE', { emoji })
    : t('CONVERSATION.REACTIONS.OPTION', { emoji });

const select = emoji => emit('select', emoji === props.current ? '' : emoji);

const expand = () => {
  isExpanded.value = true;
  emit('expand');
};
</script>

<template>
  <div class="max-w-[calc(100vw-2rem)]">
    <div
      class="flex items-center gap-0.5"
      role="group"
      :aria-label="t('CONVERSATION.REACTIONS.REACT')"
    >
      <button
        v-for="emoji in options"
        :key="emoji"
        type="button"
        data-test-id="reaction-option"
        class="flex items-center justify-center !p-0 text-xl leading-none transition-colors rounded-lg size-9 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
        :class="{ 'bg-n-alpha-2 ring-1 ring-n-brand': emoji === current }"
        :title="label(emoji)"
        :aria-label="label(emoji)"
        :aria-pressed="emoji === current"
        @click.stop="select(emoji)"
      >
        {{ emoji }}
      </button>
      <button
        type="button"
        data-test-id="reaction-more"
        class="flex items-center justify-center !p-0 transition-colors rounded-lg size-9 text-n-slate-11 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
        :title="t('CONVERSATION.REACTIONS.MORE')"
        :aria-label="t('CONVERSATION.REACTIONS.MORE')"
        :aria-expanded="isExpanded"
        @click.stop="expand"
      >
        <span class="i-lucide-plus size-5" />
      </button>
    </div>
    <div
      v-if="isExpanded && allowed.length"
      data-test-id="reaction-allowed"
      class="grid grid-cols-7 gap-0.5 mt-1 max-h-56 overflow-y-auto"
      role="group"
      :aria-label="t('CONVERSATION.REACTIONS.MORE')"
    >
      <button
        v-for="emoji in allowed"
        :key="emoji"
        type="button"
        class="flex items-center justify-center !p-0 text-xl leading-none transition-colors rounded-lg size-9 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-n-brand"
        :title="label(emoji)"
        :aria-label="label(emoji)"
        @click.stop="select(emoji)"
      >
        {{ emoji }}
      </button>
    </div>
    <EmojiIconPicker
      v-else-if="isExpanded"
      mode="emoji"
      class="!static !w-full !shadow-none !outline-none !bg-transparent"
      @select="select($event.value)"
    />
  </div>
</template>
