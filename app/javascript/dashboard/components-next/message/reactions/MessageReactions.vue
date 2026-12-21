<script setup>
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useStore } from 'dashboard/composables/store';
import FloatingMenu from 'dashboard/components/ui/ContextMenu.vue';
import ReactionChips from './ReactionChips.vue';
import ReactionPicker from './ReactionPicker.vue';

const props = defineProps({
  conversationId: { type: Number, required: true },
  messageId: { type: Number, required: true },
  // [{ side, emoji, user }], at most one of the customer and one of the company.
  reactions: { type: Array, required: true },
  // The emoji the company has on the message now.
  current: { type: String, default: '' },
  canReact: { type: Boolean, default: false },
  allowed: { type: Array, default: () => [] },
  alignEnd: { type: Boolean, default: false },
});

const PICKER_HEIGHT = 56;

const store = useStore();
const { t } = useI18n();
const pickerPosition = ref(null);
let opener = null;

const openPicker = event => {
  opener = event.currentTarget;
  const { left, top } = opener.getBoundingClientRect();
  pickerPosition.value = { x: left, y: top - PICKER_HEIGHT };
};

const closePicker = () => {
  pickerPosition.value = null;
  opener?.focus({ preventScroll: true });
  opener = null;
};

// No emoji removes the reaction.
const react = async emoji => {
  try {
    await store.dispatch('reactToMessage', {
      conversationId: props.conversationId,
      messageId: props.messageId,
      emoji,
    });
  } catch (error) {
    useAlert(error?.response?.data?.error || t('CONVERSATION.REACTIONS.ERROR'));
  }
};

const selectAndClose = emoji => {
  closePicker();
  react(emoji);
};

defineExpose({ react });
</script>

<template>
  <button
    v-if="canReact"
    type="button"
    data-test-id="react-button"
    class="absolute flex items-center justify-center !p-0 transition-opacity -translate-y-1/2 rounded-full opacity-0 top-1/2 start-full ms-1 size-7 text-n-slate-11 bg-n-alpha-2 hover:text-n-slate-12 focus-visible:opacity-100 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand group-hover/reactions:opacity-100 [@media(hover:none)]:hidden"
    :class="{ '!opacity-100': pickerPosition }"
    :title="t('CONVERSATION.REACTIONS.REACT')"
    :aria-label="t('CONVERSATION.REACTIONS.REACT')"
    aria-haspopup="menu"
    @click.stop="openPicker"
  >
    <span class="i-lucide-smile-plus size-4" />
  </button>
  <ReactionChips
    v-if="reactions.length"
    class="absolute -bottom-4"
    :class="alignEnd ? 'end-2' : 'start-2'"
    :reactions="reactions"
    :can-react="canReact"
    @open="openPicker"
  />
  <FloatingMenu
    v-if="pickerPosition"
    :x="pickerPosition.x"
    :y="pickerPosition.y"
    @close="closePicker"
  >
    <div
      class="p-1 shadow-xl rounded-xl bg-n-background outline outline-1 outline-n-weak"
    >
      <ReactionPicker
        :current="current"
        :allowed="allowed"
        @select="selectAndClose"
      />
    </div>
  </FloatingMenu>
</template>
